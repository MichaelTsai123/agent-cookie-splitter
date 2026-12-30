// agent-cookie-splitter.exe - single-file Windows launcher.
//
// The GUI itself is the bundled PowerShell script (cookie-splitter-gui.ps1
// + src/CookieSplitter.psm1, embedded below from payload/). This launcher
// extracts those two files to a temp folder and runs them with the
// Windows PowerShell that ships with Windows, in STA mode for WinForms.
// Generated cookie files go to the folder containing this .exe.
//
// Build (from this directory, after refreshing payload/):
//   GOOS=windows GOARCH=amd64 go build -trimpath -ldflags "-s -w -H windowsgui" -o agent-cookie-splitter.exe .
// Or run build.ps1 on Windows / build.sh on Linux/macOS.
package main

import (
	_ "embed"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"unsafe"
)

//go:embed payload/cookie-splitter-gui.ps1
var guiScript []byte

//go:embed payload/src/CookieSplitter.psm1
var module []byte

//go:embed payload/icon.ico
var icon []byte

const version = "1.2.8"

func messageBox(text string) {
	user32 := syscall.NewLazyDLL("user32.dll")
	proc := user32.NewProc("MessageBoxW")
	title, _ := syscall.UTF16PtrFromString("agent-cookie-splitter")
	body, _ := syscall.UTF16PtrFromString(text)
	proc.Call(0, uintptr(unsafe.Pointer(body)), uintptr(unsafe.Pointer(title)), 0x10) // MB_ICONERROR
}

func fail(err error) {
	messageBox(fmt.Sprintf("啟動失敗：%v\n\n請改用 zip 版的 run-cookie-splitter-gui.bat，或到 GitHub 開 issue。", err))
	os.Exit(1)
}

func main() {
	dir := filepath.Join(os.TempDir(), "agent-cookie-splitter-"+version)
	if err := os.MkdirAll(filepath.Join(dir, "src"), 0o700); err != nil {
		fail(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "cookie-splitter-gui.ps1"), guiScript, 0o600); err != nil {
		fail(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "src", "CookieSplitter.psm1"), module, 0o600); err != nil {
		fail(err)
	}
	// Best effort: the GUI window icon. Failure just leaves the default icon.
	_ = os.WriteFile(filepath.Join(dir, "icon.ico"), icon, 0o600)

	exe, err := os.Executable()
	folder := ""
	if err == nil {
		folder = filepath.Dir(exe)
	}
	if folder == "" {
		folder, _ = os.UserHomeDir()
	}

	args := []string{"-NoProfile", "-STA", "-ExecutionPolicy", "Bypass",
		"-File", filepath.Join(dir, "cookie-splitter-gui.ps1"),
		"-Folder", folder}
	args = append(args, os.Args[1:]...)
	cmd := exec.Command("powershell.exe", args...)
	cmd.Dir = folder
	if err := cmd.Run(); err != nil {
		if exitErr, ok := err.(*exec.ExitError); ok {
			os.Exit(exitErr.ExitCode())
		}
		fail(err)
	}
}
