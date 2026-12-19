#!/usr/bin/env python3
"""A throwaway SSH/SFTP server for the integration tests (needs asyncssh).

    python3 test/fixtures/sftp_server.py ROOT_DIR

Listens on 127.0.0.1 on a free port, accepts user "test" with password
"pw", serves SFTP chrooted to ROOT_DIR, and prints "PORT <n>" once ready.
"""
import asyncio
import sys

import asyncssh


class Server(asyncssh.SSHServer):
    def begin_auth(self, username):
        return True

    def password_auth_supported(self):
        return True

    def validate_password(self, username, password):
        return username == "test" and password == "pw"


async def main(root):
    key = asyncssh.generate_private_key("ssh-ed25519")
    server = await asyncssh.create_server(
        Server,
        "127.0.0.1",
        0,
        server_host_keys=[key],
        sftp_factory=lambda chan: asyncssh.SFTPServer(chan, chroot=root.encode()),
    )
    port = server.sockets[0].getsockname()[1]
    print(f"PORT {port}", flush=True)
    await server.wait_closed()


if __name__ == "__main__":
    asyncio.run(main(sys.argv[1]))
