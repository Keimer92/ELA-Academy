package whatsapp

import (
	"bytes"
	"image"
	"image/jpeg"
)

// buildImageThumb genera la miniatura JPEG que WhatsApp muestra en el recibo.
// Sustituye a Jimp del motor Node: 32 px de ancho, calidad 50, sin dependencias
// nativas. Devuelve también el tamaño original, que es el que espera el proto.
func buildImageThumb(data []byte) ([]byte, uint32, uint32) {
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, 0, 0
	}
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	if w <= 0 || h <= 0 {
		return nil, 0, 0
	}
	const targetW = 32
	targetH := h * targetW / w
	if targetH < 1 {
		targetH = 1
	}
	dst := image.NewRGBA(image.Rect(0, 0, targetW, targetH))
	for y := 0; y < targetH; y++ {
		sy := b.Min.Y + y*h/targetH
		for x := 0; x < targetW; x++ {
			sx := b.Min.X + x*w/targetW
			dst.Set(x, y, img.At(sx, sy))
		}
	}
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, dst, &jpeg.Options{Quality: 50}); err != nil {
		return nil, 0, 0
	}
	return buf.Bytes(), uint32(w), uint32(h)
}
