"""Run from the repository root after godot --headless --import."""

import asyncio
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "server"))
from orbeat import Lobby, race_server


async def exercise(url, clients):
    async def spawn(name, code):
        client = await asyncio.create_subprocess_exec(
            "godot",
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            ".",
            "-s",
            "res://tools/network/client.gd",
            "--",
            url,
            name,
            code,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.STDOUT,
        )
        clients.append(client)
        return client

    alice = await spawn("Alice", "-")
    async for line in alice.stdout:
        print(line.decode().rstrip())
        if line.startswith(b"CODE "):
            bob = await spawn("Bob", line.decode().split()[1])
            break
    else:
        raise RuntimeError("Alice didn't create a room")

    async def collect(client):
        lines = []
        async for line in client.stdout:
            print(line.decode().rstrip(), flush=True)
            lines.append(line)
        await client.wait()
        return b"".join(lines).decode()

    text = "".join(await asyncio.gather(collect(alice), collect(bob)))
    if "ERROR" in text or any(client.returncode != 0 for client in clients):
        raise RuntimeError("Client failed")
    for line in (
        "Bob verified full window and tail",
        "Alice win",
        "Bob loss",
        "Alice draw",
        "Bob draw",
        "Bob dropped",
        "Alice forfeit_win",
    ):
        if line not in text:
            raise RuntimeError(f"Missing: {line}")


async def main():
    lobby = Lobby()
    clients = []
    async with race_server(lobby, "127.0.0.1", 0, ["https://orbeat.nasirk.ca"]) as server:
        port = server.sockets[0].getsockname()[1]
        try:
            await asyncio.wait_for(exercise(f"ws://127.0.0.1:{port}/race", clients), 30)
        finally:
            for client in clients:
                if client.returncode is None:
                    client.kill()
                    await client.wait()
    if lobby.players or lobby.rooms or lobby.queue:
        raise RuntimeError("Lobby did not drain")
    print("PASS: two headless clients, three races, lobby empty")


if __name__ == "__main__":
    asyncio.run(main())
