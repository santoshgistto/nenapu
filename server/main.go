package main

import (
	"log"

	"nenapu/server/internal/app"
)

func main() {
	if err := app.New().Execute(); err != nil {
		log.Fatal(err)
	}
}
