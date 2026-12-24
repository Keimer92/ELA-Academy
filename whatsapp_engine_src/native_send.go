package whatsapp

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"google.golang.org/protobuf/proto"
)

// ackWatch vigila un mensaje ya enviado: avisa si el servidor tarda en
// confirmar (30 s) y si nunca confirma (90 s), igual que el motor Node.
type ackWatch struct {
	number  string
	pending *time.Timer
	final   *time.Timer
}

// waitSocket espera a que el websocket esté abierto (sirve también antes de
// vincular, cuando todavía no hay sesión).
func (m *nativeMotor) waitSocket(timeout time.Duration) *whatsmeow.Client {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		m.mu.Lock()
		client := m.client
		m.mu.Unlock()
		if client != nil && client.IsConnected() {
			return client
		}
		select {
		case <-time.After(250 * time.Millisecond):
		case <-m.ctx.Done():
			return nil
		}
	}
	return nil
}

// waitClient espera a que haya sesión vinculada y conexión lista.
func (m *nativeMotor) waitClient(timeout time.Duration) (*whatsmeow.Client, bool) {
	deadline := time.Now().Add(timeout)
	hadClient := false
	for time.Now().Before(deadline) {
		m.mu.Lock()
		client, connected := m.client, m.connected
		m.mu.Unlock()
		if client != nil {
			hadClient = true
		}
		if client != nil && connected && client.IsConnected() {
			return client, true
		}
		select {
		case <-time.After(250 * time.Millisecond):
		case <-m.ctx.Done():
			return nil, hadClient
		}
	}
	return nil, hadClient
}

// resolveRecipient valida el número contra WhatsApp y devuelve el JID que usa
// el servidor (puede ser LID si la cuenta migró). Si la consulta falla por red
// no bloquea el envío: cae al JID clásico.
func (m *nativeMotor) resolveRecipient(client *whatsmeow.Client, number string) (types.JID, bool) {
	fallback := types.NewJID(number, types.DefaultUserServer)
	ctx, cancel := context.WithTimeout(m.ctx, 15*time.Second)
	defer cancel()
	resp, err := client.IsOnWhatsApp(ctx, []string{number})
	if err != nil || len(resp) == 0 {
		return fallback, true
	}
	for _, r := range resp {
		if r.Query != number && r.JID.User != number {
			continue
		}
		if !r.IsIn {
			return fallback, false
		}
		if !r.JID.IsEmpty() {
			return r.JID, true
		}
	}
	return fallback, true
}

// checkNumber consulta a WhatsApp si un número tiene cuenta y responde con
// CHECK_RESULT:<numero>:true|false|error. No envía ningún mensaje.
func (m *nativeMotor) checkNumber(number string) {
	client, _ := m.waitClient(15 * time.Second)
	if client == nil {
		m.emit("CHECK_RESULT:" + number + ":error")
		return
	}
	ctx, cancel := context.WithTimeout(m.ctx, 15*time.Second)
	resp, err := client.IsOnWhatsApp(ctx, []string{number})
	cancel()
	if err != nil {
		m.logf("no se pudo verificar el número %s: %v", number, err)
		m.emit("CHECK_RESULT:" + number + ":error")
		return
	}
	exists := false
	for _, r := range resp {
		if r.Query != number && r.JID.User != number {
			continue
		}
		exists = r.IsIn
		break
	}
	m.emit(fmt.Sprintf("CHECK_RESULT:%s:%t", number, exists))
}

func (m *nativeMotor) sendText(number, text string) {
	m.emit("SENDING:" + number)
	client, hadClient := m.waitClient(30 * time.Second)
	if client == nil {
		if hadClient {
			m.emit("SEND_ERROR:Socket not ready (connection not open)")
		} else {
			m.emit("SEND_ERROR:Socket not ready (no active socket)")
		}
		return
	}
	jid, ok := m.resolveRecipient(client, number)
	if !ok {
		m.emit("SEND_ERROR:El número " + number + " no está registrado en WhatsApp")
		return
	}

	ctx, cancel := context.WithTimeout(m.ctx, 40*time.Second)
	resp, err := client.SendMessage(ctx, jid, &waE2E.Message{Conversation: proto.String(text)})
	cancel()
	if err != nil {
		m.emit("SEND_ERROR:" + err.Error())
		m.retryText(jid, number, text)
		return
	}
	m.emit("SENT_CONFIRM:" + number)
	m.watchAck(resp.ID, number)
}

// retryText replica el reintento único a los 5 s del motor original.
func (m *nativeMotor) retryText(jid types.JID, number, text string) {
	select {
	case <-time.After(5 * time.Second):
	case <-m.ctx.Done():
		return
	}
	client, _ := m.waitClient(10 * time.Second)
	if client == nil {
		m.emit("SEND_RETRY_FAILED:Socket still not ready")
		return
	}
	ctx, cancel := context.WithTimeout(m.ctx, 40*time.Second)
	resp, err := client.SendMessage(ctx, jid, &waE2E.Message{Conversation: proto.String(text)})
	cancel()
	if err != nil {
		m.emit("SEND_RETRY_FAILED:" + err.Error())
		return
	}
	m.emit("SENT_RETRY_OK:" + number)
	m.watchAck(resp.ID, number)
}

func (m *nativeMotor) sendImage(number, path, caption string) {
	if _, err := os.Stat(path); err != nil {
		m.emit("IMAGE_ERROR:File not found: " + path)
		return
	}
	data, err := os.ReadFile(path)
	if err != nil {
		m.emit("IMAGE_ERROR:" + err.Error())
		return
	}
	client, hadClient := m.waitClient(30 * time.Second)
	if client == nil {
		if hadClient {
			m.emit("IMAGE_ERROR:Socket not ready (connection not open)")
		} else {
			m.emit("IMAGE_ERROR:Socket not ready (no active socket)")
		}
		return
	}
	jid, ok := m.resolveRecipient(client, number)
	if !ok {
		m.emit("IMAGE_ERROR:El número " + number + " no está registrado en WhatsApp")
		return
	}

	thumb, width, height := buildImageThumb(data)
	var lastErr error
	for attempt := 1; attempt <= 2; attempt++ {
		resp, err := m.uploadAndSendImage(client, jid, data, caption, thumb, width, height)
		if err == nil {
			m.emit("IMAGE_SENT_CONFIRM:" + number)
			m.watchAck(resp.ID, number)
			return
		}
		lastErr = err
		if attempt == 1 {
			select {
			case <-time.After(1500 * time.Millisecond):
			case <-m.ctx.Done():
				return
			}
		}
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("no se pudo enviar la imagen")
	}
	m.emit("IMAGE_ERROR:" + lastErr.Error())
}

func (m *nativeMotor) uploadAndSendImage(client *whatsmeow.Client, jid types.JID, data []byte, caption string, thumb []byte, width, height uint32) (whatsmeow.SendResponse, error) {
	ctx, cancel := context.WithTimeout(m.ctx, 60*time.Second)
	defer cancel()
	up, err := client.Upload(ctx, data, whatsmeow.MediaImage)
	if err != nil {
		return whatsmeow.SendResponse{}, err
	}
	img := &waE2E.ImageMessage{
		Mimetype:      proto.String(http.DetectContentType(data)),
		Caption:       proto.String(caption),
		FileSHA256:    up.FileSHA256,
		FileLength:    proto.Uint64(up.FileLength),
		URL:           proto.String(up.URL),
		DirectPath:    proto.String(up.DirectPath),
		MediaKey:      up.MediaKey,
		FileEncSHA256: up.FileEncSHA256,
	}
	if len(thumb) > 0 {
		img.JPEGThumbnail = thumb
		img.Width = proto.Uint32(width)
		img.Height = proto.Uint32(height)
	}
	return client.SendMessage(ctx, jid, &waE2E.Message{ImageMessage: img})
}

// pair solicita el código de vinculación por teléfono.
func (m *nativeMotor) pair(phone string) {
	if phone == "" {
		m.emit("PAIR_ERROR:Número de teléfono inválido")
		return
	}
	client := m.waitSocket(60 * time.Second)
	if client == nil {
		m.emit("PAIR_ERROR:El motor no está conectado")
		return
	}
	m.emit("PAIR_CODE:Solicitando código de vinculación para " + phone + "...")
	ctx, cancel := context.WithTimeout(m.ctx, 60*time.Second)
	defer cancel()
	code, err := client.PairPhone(ctx, phone, true, whatsmeow.PairClientChrome, "Chrome (Linux)")
	if err != nil {
		m.emit("PAIR_ERROR:" + err.Error())
		return
	}
	m.emit("PAIR_CODE:" + code)
}

func (m *nativeMotor) watchAck(id types.MessageID, number string) {
	if id == "" {
		return
	}
	w := &ackWatch{number: number}
	w.pending = time.AfterFunc(30*time.Second, func() {
		m.logf("ACK pendiente para %s", number)
		m.emit("ACK_PENDING:" + number)
	})
	w.final = time.AfterFunc(90*time.Second, func() {
		m.logf("ACK ausente para %s (posible bloqueo silencioso)", number)
		m.ackMu.Lock()
		delete(m.acks, id)
		m.ackMu.Unlock()
		m.emit("SILENT_BLOCK:" + number)
	})
	m.ackMu.Lock()
	m.acks[id] = w
	m.ackMu.Unlock()
}

func (m *nativeMotor) ackReceived(id types.MessageID, label string) {
	m.ackMu.Lock()
	w := m.acks[id]
	delete(m.acks, id)
	m.ackMu.Unlock()
	if w == nil {
		return
	}
	w.pending.Stop()
	w.final.Stop()
	m.logf("ACK %s -> %s", w.number, label)
}
