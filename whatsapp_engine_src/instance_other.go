//go:build !windows

package whatsapp

import (
	"os"
	"path/filepath"

	"golang.org/x/sys/unix"
)

// engineInstanceFile se mantiene abierto durante todo el proceso: el flock se
// libera solo al terminar el proceso, así que no quedan candados huérfanos tras
// un cierre inesperado.
var engineInstanceFile *os.File

// acquireEngineInstance evita que dos procesos lancen el motor de WhatsApp a la
// vez sobre la misma carpeta de sesión. Dos motores con las mismas credenciales
// se pisan las claves Signal y provocan "Bad MAC" y envíos que se quedan
// colgados.
func acquireEngineInstance() (bool, error) {
	dir := cfg.DataDir
	if dir == "" {
		dir = os.TempDir()
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return false, err
	}
	f, err := os.OpenFile(
		filepath.Join(dir, ".whatsapp-engine.lock"),
		os.O_CREATE|os.O_RDWR,
		0o644,
	)
	if err != nil {
		return false, err
	}
	if err := unix.Flock(int(f.Fd()), unix.LOCK_EX|unix.LOCK_NB); err != nil {
		_ = f.Close()
		if err == unix.EWOULDBLOCK {
			return false, nil
		}
		return false, err
	}
	engineInstanceFile = f
	return true, nil
}
