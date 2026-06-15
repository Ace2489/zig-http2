#!/usr/bin/python
import socket
import threading

path = ("localhost", 3000)

sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
sock.connect(path)

print("Connected..")
preface = b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"

commands = {
    "preface": preface,
    "settings": bytes([0, 0, 0, 4, 0, 0, 0, 0, 0]),
}


def format_bytes(data: bytes) -> str:
    return ", ".join(f"0x{b:02x}" for b in data)


# 1. This function runs in the background and listens for incoming data
def receive_loop(s):
    while True:
        try:
            data = s.recv(4096)
            if not data:
                print("\n[Connection closed by remote host]")
                break
            # Print the received bytes
            print(f"\nreceived {format_bytes(data)}")
            # Reprint the input prompt so you know you can still type
            print("> ", end="", flush=True)
        except OSError:
            # This exception is expected and caught when sock.close() is called
            break
        except Exception as e:
            print(f"\n[Receive error: {e}]")
            break


# 2. Start the receiver thread as a "daemon" (so it exits when the main program exits)
threading.Thread(target=receive_loop, args=(sock,), daemon=True).start()

# Main command-line loop
while True:
    cmd = input("> ").strip()
    if not cmd:
        continue
    if cmd in commands:
        sock.sendall(commands[cmd])
        print(f"sent {format_bytes(commands[cmd])}")
    elif cmd.startswith("raw "):
        try:
            data = bytes(int(x, 0) for x in cmd[4:].split())
            sock.sendall(data)
            print(f"sent {format_bytes(data)}")
        except ValueError as e:
            print(f"Error parsing hex values: {e}")
    elif cmd == "quit":
        break

# 3. Closing the socket will safely break the receiver loop
sock.close()
