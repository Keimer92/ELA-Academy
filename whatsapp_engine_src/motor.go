package whatsapp

import "io"

// motorProcess es el motor visto por el supervisor: da sus tres streams, se
// puede esperar y matar. Solo hay un motor: el nativo (whatsmeow).
type motorProcess interface {
	Stdin() io.WriteCloser
	Stdout() io.Reader
	Stderr() io.Reader
	Wait() error
	Kill() error
	ExitCode() int
}

// startMotor arranca el motor nativo y devuelve una descripción para el log de
// diagnóstico. Ya no existe el motor Node: el binario lleva whatsmeow dentro.
func startMotor(workDir, authDir string) (motorProcess, string, error) {
	m, err := startNativeMotor(workDir, authDir)
	if err != nil {
		return nil, "", err
	}
	return m, "nativo (whatsmeow) · " + authDir, nil
}

type motorStartError string

func (e motorStartError) Error() string { return string(e) }
