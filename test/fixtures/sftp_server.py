#!/usr/bin/env python3
"""A throwaway SSH/SFTP server for the integration tests (needs asyncssh).

    python3 test/fixtures/sftp_server.py ROOT_DIR [--plain-rename] [--rename-delay S]

Listens on 127.0.0.1 on a free port, accepts user "test" with password
"pw", serves SFTP chrooted to ROOT_DIR, and prints "PORT <n>" once ready.

--plain-rename    don't offer OpenSSH's posix-rename, like servers whose
                  rename refuses an existing target
--rename-delay S  wait S seconds before each rename (a slow link)
"""
import argparse
import asyncio

import asyncssh
import asyncssh.sftp


class Server(asyncssh.SSHServer):
    def begin_auth(self, username):
        return True

    def password_auth_supported(self):
        return True

    def validate_password(self, username, password):
        return username == "test" and password == "pw"


def sftp_class(rename_delay):
    class SFTP(asyncssh.SFTPServer):
        async def rename(self, oldpath, newpath):
            await asyncio.sleep(rename_delay)
            return super().rename(oldpath, newpath)

        async def posix_rename(self, oldpath, newpath):
            await asyncio.sleep(rename_delay)
            return super().posix_rename(oldpath, newpath)

    return SFTP


async def main(args):
    if args.plain_rename:
        handler = asyncssh.sftp.SFTPServerHandler
        handler._extensions = [e for e in handler._extensions if e[0] != b"posix-rename@openssh.com"]
    cls = sftp_class(args.rename_delay)
    key = asyncssh.generate_private_key("ssh-ed25519")
    server = await asyncssh.create_server(
        Server,
        "127.0.0.1",
        0,
        server_host_keys=[key],
        sftp_factory=lambda chan: cls(chan, chroot=args.root.encode()),
    )
    port = server.sockets[0].getsockname()[1]
    print(f"PORT {port}", flush=True)
    await server.wait_closed()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root")
    parser.add_argument("--plain-rename", action="store_true")
    parser.add_argument("--rename-delay", type=float, default=0)
    asyncio.run(main(parser.parse_args()))
