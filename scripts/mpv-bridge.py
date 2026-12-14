"""Connect Quickshell's pipes to mpv's private, duplex JSON IPC descriptor."""
import os
import select
import socket
import subprocess
import sys


def main():
    # No listening endpoint, authenticated URL in argv, user scripts or resume files.
    parent, child = socket.socketpair()
    options = [
        "/usr/bin/mpv", "--no-config", "--no-terminal", "--idle=yes",
        "--no-load-scripts", "--no-ytdl", "--no-autoload-files", "--no-sub-auto",
        "--no-access-references", "--drag-and-drop=no", "--no-resume-playback",
        "--no-save-position-on-quit", "--title=Finarchy", "--force-media-title=Finarchy",
        "--no-input-default-bindings", "--input-conf=" + os.path.join(os.path.dirname(__file__), "mpv-input.conf"),
        "--volume-max=100", "--sid=no", "--vo=gpu-next", "--hwdec=auto-safe",
        "--target-colorspace-hint=yes", "--video-sync=display-resample",
        f"--input-ipc-client=fd://{child.fileno()}",
    ]
    if sys.argv[1:] == ["--headless"]:
        options.extend(["--vo=null", "--ao=null", "--hwdec=no", "--video-sync=audio"])
    with parent, child:
        player = subprocess.Popen(options, pass_fds=(child.fileno(),),
                                  stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL)
        child.close()
        try:
            while True:
                ready, _, _ = select.select([0, parent], [], [])
                if 0 in ready:
                    data = os.read(0, 65536)
                    if not data:
                        break
                    parent.sendall(data)
                if parent in ready:
                    data = parent.recv(65536)
                    if not data:
                        break
                    sys.stdout.buffer.write(data)
                    sys.stdout.buffer.flush()
        finally:
            # mpv exits on IPC disconnect, including an unexpected shell exit.
            parent.close()
            try:
                player.wait(timeout=3)
            except subprocess.TimeoutExpired:
                player.kill()
                player.wait()
    return player.returncode


if __name__ == "__main__":
    sys.exit(main())
