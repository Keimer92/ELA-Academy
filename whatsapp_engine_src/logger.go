package whatsapp

import (
	"fmt"
	"log"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"
)

// Paridad con commands/whatsapp.rs: un único whatsapp.log en AppData con
// rotación de 5 MB y 3 archivos históricos.
const (
	logMaxBytes  = 5 * 1024 * 1024
	logMaxFiles  = 3
	diagMaxBytes = 10 * 1024 * 1024
)

var (
	logPathOnce sync.Once
	logPath     string

	diagPathOnce sync.Once
	diagPath     string

	diagMu       sync.Mutex
	diagLastLine string
	diagRepeat   int
	diagStarted  bool
)

func logFilePath() string {
	logPathOnce.Do(func() {
		dir := cfg.DataDir
		_ = os.MkdirAll(dir, 0o755)
		logPath = filepath.Join(dir, "whatsapp.log")
	})
	return logPath
}

// desktopDir resuelve el Escritorio real del usuario (incluye el caso en que
// OneDrive lo redirige). Si no existe ninguno, cae en la carpeta del usuario.
func desktopDir() string {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return ""
	}
	candidates := make([]string, 0, 5)
	if od := strings.TrimSpace(os.Getenv("OneDrive")); od != "" {
		candidates = append(candidates, filepath.Join(od, "Desktop"))
	}
	candidates = append(candidates,
		filepath.Join(home, "Desktop"),
		filepath.Join(home, "OneDrive", "Desktop"),
		filepath.Join(home, "Escritorio"),
	)
	for _, c := range candidates {
		if info, err := os.Stat(c); err == nil && info.IsDir() {
			return c
		}
	}
	return home
}

// diagFilePath es el log pensado para que el usuario lo envíe: en el Escritorio
// y con todo lo que hace el motor (conexión, QR, envíos y errores).
func diagFilePath() string {
	diagPathOnce.Do(func() {
		dir := desktopDir()
		if dir == "" {
			dir = cfg.DataDir
		}
		diagPath = filepath.Join(dir, cfg.AppName+"-WhatsApp.log")
	})
	return diagPath
}

func rotateLog(path string) {
	info, err := os.Stat(path)
	if err != nil || info.Size() < logMaxBytes {
		return
	}
	_ = os.Remove(fmt.Sprintf("%s.%d", path, logMaxFiles))
	for i := logMaxFiles - 1; i >= 1; i-- {
		_ = os.Rename(fmt.Sprintf("%s.%d", path, i), fmt.Sprintf("%s.%d", path, i+1))
	}
	_ = os.Rename(path, path+".1")
}

func rotateDiag(path string) {
	info, err := os.Stat(path)
	if err != nil || info.Size() < diagMaxBytes {
		return
	}
	_ = os.Remove(path + ".1")
	_ = os.Rename(path, path+".1")
}

// writeDiag escribe en el log del Escritorio. Las líneas idénticas consecutivas
// se agrupan para que un fallo en bucle (p. ej. "Bad MAC" cada 5 s) no llene el
// archivo y siga siendo legible.
func writeDiag(line string) {
	diagMu.Lock()
	defer diagMu.Unlock()

	if !diagStarted {
		diagStarted = true
		diagLastLine = ""
		diagRepeat = 0
	}

	if line == diagLastLine {
		diagRepeat++
		if diagRepeat != 10 && diagRepeat != 100 && diagRepeat != 1000 && diagRepeat%10000 != 0 {
			return
		}
		line = fmt.Sprintf("%s  [repetido x%d]", line, diagRepeat)
	} else {
		diagLastLine = line
		diagRepeat = 1
	}

	path := diagFilePath()
	rotateDiag(path)
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	defer f.Close()
	fmt.Fprintf(f, "[%s] %s\n", time.Now().Format("2006-01-02 15:04:05"), line)
}

// waDiag registra una línea sólo en el log de diagnóstico del Escritorio.
func waDiag(tag, msg string) {
	if tag != "" {
		writeDiag("[" + tag + "] " + msg)
		return
	}
	writeDiag(msg)
}

// DiagFromFrontend vuelca al log de diagnóstico un mensaje generado en la UI
// (por ejemplo, el fallo al generar o enviar el recibo). Así el archivo del
// Escritorio reúne el lado Go y el lado interfaz en una sola traza.
func DiagFromFrontend(msg string) {
	if strings.TrimSpace(msg) == "" {
		return
	}
	waDiag("UI", msg)
}

// InitDiagnostics crea el log del Escritorio al abrir la aplicación, sin
// esperar a que arranque el motor de WhatsApp. Si el Escritorio no se puede
// escribir (antivirus, acceso a carpetas controlado, Escritorio redirigido a
// una ruta inexistente), cae en AppData y deja constancia en app.log.
func InitDiagnostics() {
	path := diagFilePath()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		fallbackDiag(fmt.Sprintf("no se pudo preparar %s: %v", path, err))
	} else if f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644); err != nil {
		fallbackDiag(fmt.Sprintf("no se pudo escribir %s: %v", path, err))
	} else {
		f.Close()
	}
	log.Printf("log de diagnóstico de WhatsApp: %s", diagFilePath())
	writeDiag("========== INICIO DE APLICACIÓN ==========")
	writeDiag(fmt.Sprintf("%s %s | %s | perfil=%s", cfg.AppName, cfg.AppVersion, runtime.GOOS, profileName()))
	writeDiag("usuario: " + os.Getenv("USERNAME"))
	writeDiag("archivo: " + diagFilePath())
}

// fallbackDiag mueve el log a AppData cuando el Escritorio no es escribible.
func fallbackDiag(motivo string) {
	diagPath = filepath.Join(cfg.DataDir, cfg.AppName+"-WhatsApp.log")
	log.Printf("⚠️ log de diagnóstico movido a %s (%s)", diagPath, motivo)
}

// DiagHeader deja una cabecera con el entorno del motor al abrir una sesión.
// Se llama una vez por arranque del sidecar.
func DiagHeader(lines ...string) {
	writeDiag("========== NUEVA SESIÓN ==========")
	writeDiag(fmt.Sprintf("%s %s | %s | perfil=%s", cfg.AppName, cfg.AppVersion, runtime.GOOS, profileName()))
	writeDiag("log de diagnóstico: " + diagFilePath())
	for _, l := range lines {
		writeDiag(l)
	}
	writeDiag("==================================")
}

func profileName() string {
	if p := strings.TrimSpace(cfg.Profile); p != "" {
		return p
	}
	return "default"
}

func waLog(msg string) {
	path := logFilePath()
	rotateLog(path)
	if f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644); err == nil {
		fmt.Fprintf(f, "[%s] %s\n", time.Now().Format("2006-01-02 15:04:05"), msg)
		f.Close()
	}
	// El log del Escritorio recibe todo lo mismo: así un reporte de error trae
	// también lo que escribió el motor.
	writeDiag(msg)
}

func waTrace(format string, a ...any) {
	line := "WA_TRACE: " + fmt.Sprintf(format, a...)
	fmt.Println(line)
	waLog(line)
}

func waCritical(format string, a ...any) {
	line := "WA_CRITICAL: " + fmt.Sprintf(format, a...)
	fmt.Fprintln(os.Stderr, line)
	waLog(line)
}

func cleanNumber(number string) string {
	return strings.NewReplacer("+", "", "-", "", " ", "").Replace(number)
}

// describeFile indica si el archivo que se va a enviar existe y su tamaño: un
// recibo sin imagen en disco es la causa más común de "no se envió".
func describeFile(path string) string {
	info, err := os.Stat(path)
	if err != nil {
		return path + " (NO EXISTE)"
	}
	return fmt.Sprintf("%s (%d bytes)", path, info.Size())
}

// describeAuthDir resume el estado de la sesión guardada: si existe, cuántos
// archivos tiene y cuándo se escribió creds.json. Sirve para distinguir "no hay
// sesión" de "la sesión se guardó pero el motor no la lee".
func describeAuthDir(dir string) string {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return "no existe"
	}
	if len(entries) == 0 {
		return "vacía"
	}
	out := fmt.Sprintf("%d archivos", len(entries))
	// Motor nativo: una sola base sqlite. Motor Node: creds.json de Baileys.
	if info, err := os.Stat(filepath.Join(dir, "whatsmeow.db")); err == nil {
		out += fmt.Sprintf(", whatsmeow.db %d bytes (%s)", info.Size(), info.ModTime().Format("2006-01-02 15:04:05"))
	} else if info, err := os.Stat(filepath.Join(dir, "creds.json")); err == nil {
		out += fmt.Sprintf(", creds.json %d bytes (%s, Baileys)", info.Size(), info.ModTime().Format("2006-01-02 15:04:05"))
	} else {
		out += ", SIN sesión"
	}
	return out
}
