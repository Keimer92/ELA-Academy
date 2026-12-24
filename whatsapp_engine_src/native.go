package whatsapp

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/appstate"
	"go.mau.fi/whatsmeow/proto/waCompanionReg"
	"go.mau.fi/whatsmeow/store"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	wameowLog "go.mau.fi/whatsmeow/util/log"
	"google.golang.org/protobuf/proto"

	// Driver SQLite en Go puro: sin CGO ni DLLs, el binario viaja solo.
	_ "modernc.org/sqlite"
)

// defaultLinkedDeviceName es el nombre histórico que WhatsApp muestra en
// "Dispositivos vinculados" cuando la app no aporta un AppName propio.
const defaultLinkedDeviceName = "Keimer Labs"

// linkedDeviceName es el nombre que WhatsApp muestra en "Dispositivos
// vinculados" para este motor. whatsmeow usa "whatsmeow" por defecto; se
// sobreescribe con el nombre de la app (Options.AppName: "GymPro",
// "ELA Academy", etc.) para que cada vínculo se identifique con su app.
func linkedDeviceName() string {
	name := strings.TrimSpace(cfg.AppName)
	if name == "" || strings.EqualFold(name, "app") || strings.EqualFold(name, "whatsapp") {
		return defaultLinkedDeviceName
	}
	// El campo Os viaja en el payload de emparejamiento: sin saltos de línea
	// ni caracteres de control.
	name = strings.Map(func(r rune) rune {
		if r == '\n' || r == '\r' || r == '\t' {
			return ' '
		}
		if r < 0x20 {
			return -1
		}
		return r
	}, name)
	name = strings.Join(strings.Fields(name), " ")
	if name == "" {
		return defaultLinkedDeviceName
	}
	return name
}

// configureDeviceIdentity fija el nombre visible y la plataforma del
// dispositivo antes de registrar la sesión (solo afecta a vínculos nuevos).
// PlatformType ANDROID_PHONE hace que WhatsApp muestre el icono de teléfono
// Android en "Dispositivos vinculados" en lugar del icono genérico de
// escritorio.
func configureDeviceIdentity() {
	if store.DeviceProps == nil {
		return
	}
	store.DeviceProps.Os = proto.String(linkedDeviceName())
	store.DeviceProps.PlatformType = waCompanionReg.DeviceProps_ANDROID_PHONE.Enum()
}

// nativeMotor es el motor de WhatsApp escrito en Go (whatsmeow). Habla el mismo
// protocolo de líneas que el bundle Node: recibe comandos JSON por stdin y
// escribe STATUS:/QR:/SENT_CONFIRM: por stdout, de modo que el supervisor y las
// apps no cambian.
type nativeMotor struct {
	workDir string
	authDir string

	ctx    context.Context
	cancel context.CancelFunc

	inR *io.PipeReader
	inW *io.PipeWriter

	stdoutR io.Reader
	stderrR io.Reader

	out *streamWriter
	err *streamWriter

	done     chan struct{}
	closeOne sync.Once
	exitCode int

	mu         sync.Mutex
	client     *whatsmeow.Client
	container  *sqlstore.Container
	connected  bool
	closing    bool
	connecting bool
	retries    int
	generation uint64

	watchdog *time.Timer

	cfg motorConfig

	jobs   chan func()
	jobOne sync.Once

	ackMu sync.Mutex
	acks  map[types.MessageID]*ackWatch

	sendMu    sync.Mutex
	sendTimes []time.Time
}

type motorConfig struct {
	connectTimeout time.Duration
	sendDelay      time.Duration
	maxWindowSends int
	window         time.Duration
}

func defaultMotorConfig() motorConfig {
	return motorConfig{
		connectTimeout: 60 * time.Second,
		sendDelay:      5 * time.Second,
		maxWindowSends: 20,
		window:         60 * time.Second,
	}
}

// startNativeMotor crea los pipes y arranca el motor en segundo plano. El
// supervisor los consume como si fueran los del proceso Node.
func startNativeMotor(workDir, authDir string) (*nativeMotor, error) {
	return newNativeMotor(workDir, authDir, true)
}

// newNativeMotor arma el motor; autoStart=false deja los pipes listos sin
// conectar (tests del protocolo).
func newNativeMotor(workDir, authDir string, autoStart bool) (*nativeMotor, error) {
	configureDeviceIdentity()
	if err := os.MkdirAll(authDir, 0o755); err != nil {
		return nil, fmt.Errorf("no se pudo crear la carpeta de sesión: %w", err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	inR, inW := io.Pipe()
	outR, outW := io.Pipe()
	errR, errW := io.Pipe()
	m := &nativeMotor{
		workDir: workDir,
		authDir: authDir,
		ctx:     ctx,
		cancel:  cancel,
		inR:     inR,
		inW:     inW,
		stdoutR: outR,
		stderrR: errR,
		out:     newStreamWriter(outW),
		err:     newStreamWriter(errW),
		done:    make(chan struct{}),
		cfg:     defaultMotorConfig(),
		jobs:    make(chan func(), 64),
		acks:    map[types.MessageID]*ackWatch{},
	}
	go m.run(autoStart)
	return m, nil
}

func (m *nativeMotor) Stdin() io.WriteCloser { return m.inW }
func (m *nativeMotor) Stdout() io.Reader     { return m.stdoutR }
func (m *nativeMotor) Stderr() io.Reader     { return m.stderrR }

func (m *nativeMotor) Wait() error {
	<-m.done
	return nil
}

func (m *nativeMotor) ExitCode() int {
	<-m.done
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.exitCode
}

// Kill corta el motor sin esperar el cierre ordenado.
func (m *nativeMotor) Kill() error {
	m.cancel()
	_ = m.inR.CloseWithError(io.EOF)
	m.stopClient()
	m.finish(1)
	return nil
}

// run arranca el motor y procesa comandos hasta que se cierre stdin.
func (m *nativeMotor) run(autoStart bool) {
	defer m.finish(0)
	m.emit("STATUS:init")
	if autoStart {
		go m.start()
	}

	scanner := bufio.NewScanner(m.inR)
	scanner.Buffer(make([]byte, 64*1024), 1<<20)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		if m.handleCommand(line) {
			return
		}
	}
	m.shutdown()
}

func (m *nativeMotor) finish(code int) {
	m.closeOne.Do(func() {
		m.cancel()
		m.mu.Lock()
		m.exitCode = code
		m.mu.Unlock()
		m.clearWatchdog()
		m.stopClient()
		m.out.close()
		m.err.close()
		_ = m.inR.Close()
		close(m.done)
	})
}

// handleCommand procesa una línea de stdin. Devuelve true si hay que salir.
func (m *nativeMotor) handleCommand(line string) bool {
	var cmd motorCommand
	if err := json.Unmarshal([]byte(line), &cmd); err != nil {
		m.emit("ENGINE_ERROR:" + err.Error())
		return false
	}
	switch cmd.Type {
	case "shutdown":
		m.shutdown()
		return true
	case "config":
		m.applyConfig(cmd)
		m.emit("CONFIG_RECEIVED:ok")
	case "send":
		number, text := cleanNumber(scalarString(cmd.Number)), cmd.Text
		m.enqueue(func() { m.sendText(number, text) })
	case "send_image":
		number := cleanNumber(scalarString(cmd.Number))
		path, caption := cmd.ImagePath, cmd.Caption
		m.enqueue(func() { m.sendImage(number, path, caption) })
	case "check":
		number := cleanNumber(scalarString(cmd.Number))
		m.enqueue(func() { m.checkNumber(number) })
	case "pair":
		phone := cleanNumber(scalarString(cmd.PhoneNumber))
		go m.pair(phone)
	case "logout":
		// Desvincula en el servidor (quita el dispositivo de "Dispositivos
		// vinculados") y limpia la sesión local. Bloquea el bucle de comandos
		// a propósito: el proceso termina justo después.
		m.logout()
		return true
	}
	return false
}

func (m *nativeMotor) applyConfig(cmd motorCommand) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if cmd.ConnectTimeoutMs > 0 {
		m.cfg.connectTimeout = time.Duration(cmd.ConnectTimeoutMs) * time.Millisecond
	}
	if cmd.Rate != nil {
		if cmd.Rate.SendDelayMs >= 0 {
			m.cfg.sendDelay = time.Duration(cmd.Rate.SendDelayMs) * time.Millisecond
		}
		if cmd.Rate.MaxWindowSends > 0 {
			m.cfg.maxWindowSends = cmd.Rate.MaxWindowSends
		}
		if cmd.Rate.WindowMs > 0 {
			m.cfg.window = time.Duration(cmd.Rate.WindowMs) * time.Millisecond
		}
	}
}

// enqueue serializa los envíos y aplica el rate-limit del motor original.
func (m *nativeMotor) enqueue(job func()) {
	m.jobOne.Do(func() {
		go func() {
			for {
				select {
				case <-m.ctx.Done():
					return
				case j := <-m.jobs:
					m.waitForWindowSlot()
					m.recordSend()
					j()
					m.mu.Lock()
					delay := m.cfg.sendDelay
					m.mu.Unlock()
					if delay > 0 {
						select {
						case <-time.After(delay):
						case <-m.ctx.Done():
							return
						}
					}
				}
			}
		}()
	})
	select {
	case m.jobs <- job:
	case <-m.ctx.Done():
	}
}

func (m *nativeMotor) waitForWindowSlot() {
	for {
		m.mu.Lock()
		window, max := m.cfg.window, m.cfg.maxWindowSends
		m.mu.Unlock()
		m.sendMu.Lock()
		now := time.Now()
		cut := now.Add(-window)
		kept := m.sendTimes[:0]
		for _, t := range m.sendTimes {
			if t.After(cut) {
				kept = append(kept, t)
			}
		}
		m.sendTimes = kept
		hasSlot := len(m.sendTimes) < max
		m.sendMu.Unlock()
		if hasSlot {
			return
		}
		select {
		case <-time.After(time.Second):
		case <-m.ctx.Done():
			return
		}
	}
}

func (m *nativeMotor) recordSend() {
	m.sendMu.Lock()
	m.sendTimes = append(m.sendTimes, time.Now())
	m.sendMu.Unlock()
}

// ── ciclo de vida ──────────────────────────────────────────────────────────

func (m *nativeMotor) start() {
	m.mu.Lock()
	if m.closing || m.connecting {
		m.mu.Unlock()
		return
	}
	m.connecting = true
	authDir := m.authDir
	m.mu.Unlock()

	m.emit("STATUS:starting")
	if err := os.MkdirAll(authDir, 0o755); err != nil {
		m.emit("ENGINE_ERROR:no se pudo crear la sesión: " + err.Error())
		m.mu.Lock()
		m.connecting = false
		m.mu.Unlock()
		return
	}

	dbPath := filepath.Join(authDir, "whatsmeow.db")
	dsn := "file:" + filepath.ToSlash(dbPath) + "?_pragma=foreign_keys(1)&_pragma=busy_timeout(10000)&_pragma=journal_mode(WAL)"
	container, err := sqlstore.New(m.ctx, "sqlite", dsn, m.logger("store"))
	if err != nil {
		m.emit("ENGINE_ERROR:no se pudo abrir la sesión: " + err.Error())
		m.mu.Lock()
		m.connecting = false
		m.mu.Unlock()
		m.scheduleRestart(5*time.Second, false)
		return
	}
	device, err := container.GetFirstDevice(m.ctx)
	if err != nil {
		m.emit("ENGINE_ERROR:no se pudo leer la sesión: " + err.Error())
		_ = container.Close()
		m.mu.Lock()
		m.connecting = false
		m.mu.Unlock()
		m.scheduleRestart(5*time.Second, false)
		return
	}
	hadSession := device.ID != nil
	m.emit("STATUS:auth_ready")

	client := whatsmeow.NewClient(device, m.logger("wa"))
	client.AddEventHandler(m.handleEvent)

	m.mu.Lock()
	m.container = container
	m.client = client
	m.connecting = false
	m.mu.Unlock()

	m.emit("STATUS:socket_creating")
	// GetQRChannel solo es válido sin sesión: si ya hay usuario vinculado
	// devuelve error y el motor nunca llegaría a conectar.
	if !hadSession {
		qrChan, err := client.GetQRChannel(m.ctx)
		if err != nil {
			m.emit("ENGINE_ERROR:no se pudo preparar el QR: " + err.Error())
			m.scheduleRestart(5*time.Second, false)
			return
		}
		go m.watchQR(qrChan, hadSession)
		m.armWatchdog()
	}
	if err := client.Connect(); err != nil {
		m.emit("ENGINE_ERROR:no se pudo conectar: " + err.Error())
		m.scheduleRestart(5*time.Second, false)
	}
}

func (m *nativeMotor) watchQR(ch <-chan whatsmeow.QRChannelItem, hadSession bool) {
	for {
		select {
		case <-m.ctx.Done():
			return
		case item, ok := <-ch:
			if !ok {
				return
			}
			switch {
			case item.Event == whatsmeow.QRChannelEventCode:
				m.clearWatchdog()
				m.emit("QR:" + item.Code)
			case item.Event == whatsmeow.QRChannelEventError:
				if item.Error != nil {
					m.emit("QR_ERROR:" + item.Error.Error())
				}
			case item.Event == "timeout":
				if !hadSession {
					m.emit("STATUS:error:QR expirado. Mostrando nuevo código QR...")
					m.scheduleRestart(time.Second, true)
				}
			}
		}
	}
}

func (m *nativeMotor) handleEvent(raw any) {
	switch evt := raw.(type) {
	case *events.Connected:
		m.mu.Lock()
		m.connected = true
		m.retries = 0
		client := m.client
		m.mu.Unlock()
		m.clearWatchdog()
		m.emitConnected(client)
	case *events.PushNameSetting:
		// El usuario cambió su nombre de perfil desde el teléfono: Store.PushName
		// ya está actualizado; reemitimos connected para refrescar la UI.
		m.mu.Lock()
		client := m.client
		m.mu.Unlock()
		if client != nil {
			m.emitConnected(client)
		}
	case *events.Disconnected:
		m.mu.Lock()
		m.connected = false
		m.retries++
		retries := m.retries
		closing := m.closing
		m.mu.Unlock()
		if closing {
			return
		}
		m.emit("STATUS:disconnected:conexión interrumpida")
		if retries > 5 {
			m.emit("STATUS:error:Falla de conexión persistente. Reintenta manualmente.")
			m.mu.Lock()
			m.retries = 0
			m.mu.Unlock()
			m.scheduleRestart(time.Second, false)
		} else {
			m.emit("STATUS:restarting")
			m.scheduleRestart(5*time.Second, false)
		}
	case *events.StreamReplaced:
		// Otra sesión con las mismas claves (p. ej. dos ventanas): no se borra la
		// sesión, solo se avisa y se reintenta; borrarla obligaría a re-escanear.
		m.emit("STATUS:session_invalid")
		m.emit("STATUS:account_conflict")
		m.scheduleRestart(5*time.Second, false)
	case *events.LoggedOut:
		m.emit("STATUS:session_invalid")
		if evt.OnConnect && evt.Reason == events.ConnectFailureLoggedOut {
			m.emit("STATUS:account_conflict")
		}
		m.resetSession()
	case *events.Receipt:
		if evt.Type == types.ReceiptTypeDelivered || evt.Type == types.ReceiptTypeRead || evt.Type == types.ReceiptTypePlayed {
			for _, id := range evt.MessageIDs {
				m.ackReceived(id, string(evt.Type))
			}
		}
	case *events.ConnectFailure:
		m.emit("STATUS:disconnected:no se pudo conectar con WhatsApp")
	}
}

// sanitizeClientField limpia un campo de client_info: el protocolo separa con
// "||" y cada evento es una sola línea, así que no pueden aparecer ni "||" ni
// saltos de línea dentro de un valor (p. ej. en un nombre de perfil).
func sanitizeClientField(s string) string {
	s = strings.ReplaceAll(s, "\r", " ")
	s = strings.ReplaceAll(s, "\n", " ")
	s = strings.ReplaceAll(s, "||", "|")
	return strings.TrimSpace(s)
}

// formatClientInfo arma el valor de client_info que esperan los consumidores:
// nombre||teléfono||foto. El nombre es el push name (nombre de perfil) de la
// cuenta vinculada; si aún no se conoce queda vacío.
func formatClientInfo(name, phone, pic string) string {
	return sanitizeClientField(name) + "||" + sanitizeClientField(phone) + "||" + sanitizeClientField(pic)
}

// ownPushName devuelve el nombre de perfil de la cuenta vinculada. whatsmeow
// lo guarda en Store.PushName cuando sincroniza el app state (setting_pushName).
func ownPushName(client *whatsmeow.Client) string {
	if client == nil || client.Store == nil {
		return ""
	}
	if name := strings.TrimSpace(client.Store.PushName); name != "" {
		return name
	}
	return strings.TrimSpace(client.Store.BusinessName)
}

// refreshOwnName fuerza una sincronización del app state para obtener el push
// name si todavía no estaba guardado (p. ej. justo después de vincular). Al
// terminar vuelve a emitir "connected" con el nombre ya relleno.
func (m *nativeMotor) refreshOwnName(client *whatsmeow.Client) {
	if client == nil || m.ctx.Err() != nil {
		return
	}
	ctx, cancel := context.WithTimeout(m.ctx, 20*time.Second)
	err := client.FetchAppState(ctx, appstate.WAPatchRegularHigh, false, false)
	cancel()
	if err != nil {
		m.logf("no se pudo sincronizar el app state para leer el nombre: %v", err)
		return
	}
	if name := ownPushName(client); name != "" {
		m.emitConnected(client)
	}
}

func (m *nativeMotor) emitConnected(client *whatsmeow.Client) {
	if client == nil || client.Store.ID == nil {
		m.emit("STATUS:connected:" + formatClientInfo("", "", ""))
		return
	}
	user := client.Store.ID.User
	name := ownPushName(client)
	pic := ""
	ctx, cancel := context.WithTimeout(m.ctx, 5*time.Second)
	if info, err := client.GetProfilePictureInfo(ctx, client.Store.ID.ToNonAD(), nil); err == nil && info != nil {
		pic = info.URL
	}
	cancel()
	m.emit("STATUS:connected:" + formatClientInfo(name, user, pic))
	// Tras vincular, el nombre aún no está en el store: se sincroniza el app
	// state en segundo plano y se reemite connected cuando aparezca.
	if name == "" {
		go m.refreshOwnName(client)
	}
}

// resetSession borra la sesión y vuelve a empezar para mostrar un QR nuevo.
func (m *nativeMotor) resetSession() {
	m.mu.Lock()
	client := m.client
	m.client = nil
	m.connected = false
	m.mu.Unlock()
	if client != nil {
		client.Disconnect()
		ctx, cancel := context.WithTimeout(m.ctx, 10*time.Second)
		_ = client.Store.Delete(ctx)
		cancel()
	}
	m.closeContainer()
	m.clearNativeStore()
	m.emit("STATUS:session_cleared")
	m.scheduleRestart(time.Second, false)
}

// clearNativeStore borra la base de whatsmeow para forzar una sesión nueva.
func (m *nativeMotor) clearNativeStore() {
	for _, suffix := range []string{"", "-wal", "-shm"} {
		_ = os.Remove(filepath.Join(m.authDir, "whatsmeow.db"+suffix))
	}
}

func (m *nativeMotor) scheduleRestart(delay time.Duration, clear bool) {
	m.mu.Lock()
	if m.closing {
		m.mu.Unlock()
		return
	}
	m.generation++
	gen := m.generation
	m.mu.Unlock()

	// Se cierra el cliente y la base antes de reintentar: start() abre un
	// contenedor nuevo y no debe quedar otro abierto sobre el mismo archivo.
	m.stopClient()
	if clear {
		m.clearNativeStore()
	}
	time.AfterFunc(delay, func() {
		m.mu.Lock()
		current := m.generation == gen && !m.closing
		m.mu.Unlock()
		if current {
			m.start()
		}
	})
}

func (m *nativeMotor) armWatchdog() {
	m.clearWatchdog()
	m.mu.Lock()
	timeout := m.cfg.connectTimeout
	m.mu.Unlock()
	m.watchdog = time.AfterFunc(timeout, func() {
		m.mu.Lock()
		closing, connected := m.closing, m.connected
		m.mu.Unlock()
		if closing || connected {
			return
		}
		m.emit("STATUS:error:QR expirado. Mostrando nuevo código QR...")
		m.scheduleRestart(time.Second, true)
	})
}

func (m *nativeMotor) clearWatchdog() {
	m.mu.Lock()
	t := m.watchdog
	m.watchdog = nil
	m.mu.Unlock()
	if t != nil {
		t.Stop()
	}
}

func (m *nativeMotor) stopClient() {
	m.mu.Lock()
	client := m.client
	m.client = nil
	m.mu.Unlock()
	if client != nil {
		client.Disconnect()
	}
	m.closeContainer()
}

func (m *nativeMotor) closeContainer() {
	m.mu.Lock()
	container := m.container
	m.container = nil
	m.mu.Unlock()
	if container != nil {
		_ = container.Close()
	}
}

func (m *nativeMotor) shutdown() {
	m.mu.Lock()
	if m.closing {
		m.mu.Unlock()
		return
	}
	m.closing = true
	m.mu.Unlock()
	m.clearWatchdog()
	m.stopClient()
	m.emit("STATUS:disconnected:Motor apagado")
}

// logout desvincula la sesión de verdad: pide a WhatsApp que quite este
// dispositivo (remove-companion-device) con un timeout corto y, pase o no la
// petición, desconecta y borra la sesión local. Así el teléfono deja de mostrar
// el dispositivo vinculado y la app no "revive" la sesión al reiniciar.
func (m *nativeMotor) logout() {
	m.mu.Lock()
	if m.closing {
		m.mu.Unlock()
		return
	}
	m.closing = true
	m.generation++
	client := m.client
	m.client = nil
	m.connected = false
	m.mu.Unlock()
	m.clearWatchdog()

	if client != nil {
		hasSession := client.Store != nil && client.Store.ID != nil
		if hasSession && client.IsConnected() {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			if err := client.Logout(ctx); err != nil {
				m.logf("logout remoto falló: %v", err)
				client.Disconnect()
				_ = client.Store.Delete(ctx)
			}
			cancel()
		} else {
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
			client.Disconnect()
			if hasSession {
				_ = client.Store.Delete(ctx)
			}
			cancel()
		}
	}
	m.closeContainer()
	m.clearNativeStore()
	m.emit("STATUS:session_cleared")
}

// ── salida y logs ──────────────────────────────────────────────────────────

func (m *nativeMotor) emit(line string) {
	m.out.write(line)
}

func (m *nativeMotor) logf(format string, args ...any) {
	m.err.write("[engine] " + fmt.Sprintf(format, args...))
}

// logger adapta el log de whatsmeow al stderr del motor para que el supervisor
// siga viendo los mismos diagnósticos (Bad MAC, uploads, conexión).
func (m *nativeMotor) logger(module string) wameowLog.Logger {
	return motorLogger{m: m, module: module}
}

type motorLogger struct {
	m      *nativeMotor
	module string
}

func (l motorLogger) log(level, msg string, args ...any) {
	l.m.logf("%s %s: %s", level, l.module, fmt.Sprintf(msg, args...))
}
func (l motorLogger) Errorf(msg string, args ...any) { l.log("ERROR", msg, args...) }
func (l motorLogger) Warnf(msg string, args ...any)  { l.log("WARN", msg, args...) }
func (l motorLogger) Infof(msg string, args ...any)  { l.log("INFO", msg, args...) }

// Debugf se descarta salvo con WHATSAPP_ENGINE_DEBUG=1: whatsmeow registra el
// XML crudo de cada frame y eso inundaría whatsapp.log en producción.
func (l motorLogger) Debugf(msg string, args ...any) {
	if os.Getenv("WHATSAPP_ENGINE_DEBUG") != "1" {
		return
	}
	l.log("DEBUG", msg, args...)
}
func (l motorLogger) Sub(module string) wameowLog.Logger {
	return motorLogger{m: l.m, module: l.module + "/" + module}
}

// streamWriter entrega líneas a un io.PipeWriter sin bloquear al motor: un
// lector lento o cerrado no debe colgar un envío ni el cierre.
type streamWriter struct {
	mu     sync.Mutex
	ch     chan string
	w      *io.PipeWriter
	closed bool
}

func newStreamWriter(w *io.PipeWriter) *streamWriter {
	s := &streamWriter{ch: make(chan string, 256), w: w}
	go s.pump()
	return s
}

func (s *streamWriter) write(line string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	select {
	case s.ch <- line:
	default:
		// Buffer lleno: se descarta para no bloquear el motor.
	}
}

func (s *streamWriter) pump() {
	for line := range s.ch {
		if _, err := io.WriteString(s.w, line+"\n"); err != nil {
			return
		}
	}
	_ = s.w.Close()
}

func (s *streamWriter) close() {
	s.mu.Lock()
	if !s.closed {
		s.closed = true
		close(s.ch)
	}
	s.mu.Unlock()
}

// ── comandos ───────────────────────────────────────────────────────────────

type motorCommand struct {
	Type             string   `json:"type"`
	Number           any      `json:"number"`
	Text             string   `json:"text"`
	ImagePath        string   `json:"imagePath"`
	Caption          string   `json:"caption"`
	PhoneNumber      any      `json:"phoneNumber"`
	Browser          []string `json:"browser"`
	AuthDir          string   `json:"authDir"`
	ConnectTimeoutMs int      `json:"connectTimeoutMs"`
	Rate             *struct {
		SendDelayMs    int `json:"sendDelayMs"`
		MaxWindowSends int `json:"maxWindowSends"`
		WindowMs       int `json:"windowMs"`
	} `json:"rate"`
}

func scalarString(v any) string {
	switch x := v.(type) {
	case string:
		return x
	case float64:
		return fmt.Sprintf("%.0f", x)
	case json.Number:
		return x.String()
	default:
		return ""
	}
}
