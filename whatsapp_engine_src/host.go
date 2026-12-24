package whatsapp

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

// HostOptions configura el sidecar `whatsapp-host`. Lo usan las apps que no
// pueden enlazar Go (Flutter): el host arranca el motor nativo y reenvía stdio
// tal cual, sin interpretar el protocolo.
type HostOptions struct {
	// AuthDir es la carpeta de sesión (whatsmeow.db).
	AuthDir string
	// WorkDir es el cwd del motor. Vacío = cfg.DataDir.
	WorkDir string
}

// RunHost arranca el motor nativo y reenvía stdin/stdout/stderr hasta que
// termina. Devuelve el código de salida del motor (1 si no se pudo arrancar).
func RunHost(o HostOptions) int {
	workDir := strings.TrimSpace(o.WorkDir)
	if workDir == "" {
		workDir = cfg.DataDir
	}
	if err := os.MkdirAll(workDir, 0o755); err != nil {
		fmt.Fprintf(os.Stderr, "[ERROR] no se pudo crear %s: %v\n", workDir, err)
		return 1
	}
	authDir := strings.TrimSpace(o.AuthDir)
	if authDir == "" {
		authDir = filepath.Join(workDir, "whatsapp_auth")
	}
	if err := os.MkdirAll(authDir, 0o755); err != nil {
		fmt.Fprintf(os.Stderr, "[ERROR] no se pudo crear %s: %v\n", authDir, err)
		return 1
	}

	waLog("Host: arrancando motor nativo (whatsmeow), auth=" + authDir)
	locked, err := acquireEngineInstance()
	if err != nil {
		fmt.Fprintln(os.Stderr, "[ERROR] no se pudo bloquear la sesión: "+err.Error())
		return 1
	}
	if !locked {
		fmt.Fprintln(os.Stderr, "[ERROR] ya hay otra instancia del motor de WhatsApp en ejecución.")
		return 1
	}
	motor, err := startNativeMotor(workDir, authDir)
	if err != nil {
		fmt.Fprintln(os.Stderr, "[ERROR] "+err.Error())
		return 1
	}
	return relayMotor(motor)
}

// relayMotor conecta el stdio del host con el del motor: la app sigue hablando
// el mismo protocolo de líneas.
func relayMotor(motor motorProcess) int {
	stdin := motor.Stdin()
	var wg sync.WaitGroup
	wg.Add(3)
	// La app escribe comandos en el stdin del host; se reenvían al motor. Al
	// cerrarse (la app terminó) se cierra el del motor para que salga solo.
	go func() {
		defer wg.Done()
		_, _ = io.Copy(stdin, os.Stdin)
		_ = stdin.Close()
	}()
	go func() {
		defer wg.Done()
		_, _ = io.Copy(os.Stdout, motor.Stdout())
	}()
	go func() {
		defer wg.Done()
		_, _ = io.Copy(os.Stderr, motor.Stderr())
	}()

	_ = motor.Wait()
	wg.Wait()
	code := motor.ExitCode()
	if code != 0 {
		waLog(fmt.Sprintf("Host: el motor termino con codigo %d", code))
		return code
	}
	waLog("Host: el motor termino correctamente")
	return 0
}
