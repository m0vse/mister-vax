"""Run the board as the normal user. Only the TAP peer needs a namespace."""
import subprocess
import sys


def exchange(simulator, peer):
    with subprocess.Popen([simulator, "+nettest", "+taptest"], text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as board:
        try:
            for line in board.stdout:
                if line.startswith("KA750_TX "):
                    result = subprocess.run(peer, input=line.split(" ", 1)[1],
                                            stdout=subprocess.PIPE, text=True,
                                            timeout=12, check=True)
                    reply = next(s for s in result.stdout.splitlines() if s.startswith("KA750_RX "))
                    board.stdin.write(reply.split(" ", 1)[1] + "\n")
                    board.stdin.flush()
                    break
                print(line, end="")
            else:
                raise RuntimeError("no frame from the VAX")
            output, _ = board.communicate(timeout=30)
            print(output, end="")
            if board.returncode or "PASS serial MOVW" not in output:
                raise RuntimeError("VAX did not receive the kernel reply")
        finally:
            if board.poll() is None:
                board.kill()
                board.wait()
    print("PASS VAX console to DEUNA to Linux TAP and back")


if __name__ == "__main__":
    exchange(sys.argv[1], sys.argv[2:])
