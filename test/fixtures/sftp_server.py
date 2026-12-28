#!/usr/bin/env python3
"""A throwaway SSH/SFTP server for the integration tests (needs asyncssh).

    python3 test/fixtures/sftp_server.py ROOT_DIR [--plain-rename] [--rename-delay S]

Listens on 127.0.0.1 on a free port, accepts user "test" with password
"pw", serves SFTP chrooted to ROOT_DIR, and prints "PORT <n>" once ready.

--plain-rename    don't offer OpenSSH's posix-rename, like servers whose
                  rename refuses an existing target
--rename-delay S  wait S seconds before each rename (a slow link)
--demo FILE       answer a shell request with the text in FILE (\\e is ESC),
                  then wait; used for the store screenshots. Accepts any
                  user name, and prints "HOSTKEY <type> <key>".
--auth WAY        log in with a password (as usual), only with a key (none
                  is accepted), only with the code 123456, with both the
                  password and then the code, or with both as the server's
                  own questions ("asks"), or with the password and a new
                  one of 8 letters or more ("change"); prints each password and code it
                  is given as "GIVEN <text>"
--turn-away FILE  while FILE exists, refuse every password; if it has the text
                  "cut", by hanging up; "hang", never answer. Prints each as "GIVEN <text>", as --auth
--port N          listen on port N instead of a free one
--screens DIR     answer a shell request with the text in DIR/<user>.txt
                  (as --demo), and print each piece of input the client
                  sends as "INPUT <user> <hex>" and each window size change
                  as "SIZE <user> <columns> <rows>"; for the terminal tests
"""
import argparse
import asyncio
import os

import asyncssh
import asyncssh.sftp


ANY_USER = False  # --demo: any user name, with password "pw"
AUTH = "password"  # --auth
TURN_AWAY = None  # --turn-away


CODE = "One-time password (OATH): "
NEW = "New password: "


def given(what):
    print("GIVEN", what, flush=True)


class Server(asyncssh.SSHServer):
    first = False  # --auth both: the password was right, now the code

    def connection_made(self, conn):
        self.conn = conn
        refuse = conn.send_userauth_failure

        def send_userauth_failure(partial_success):
            partial, self.partial = self.partial, False
            refuse(partial_success or partial)

        self.partial = False
        conn.send_userauth_failure = send_userauth_failure

    def begin_auth(self, username):
        return True

    def password_auth_supported(self):
        return AUTH == "password" or (AUTH == "both" and not self.first)

    def public_key_auth_supported(self):
        return AUTH == "key"

    def kbdint_auth_supported(self):
        return AUTH in ("code", "asks", "change") or (self.first if AUTH == "both" else NotImplemented)

    def get_kbdint_challenge(self, username, lang, submethods):
        self.asked = "Password: " if AUTH in ("asks", "change") else CODE
        return "", "", "", [(self.asked, False)]

    def validate_kbdint_response(self, username, responses):
        given(responses[0])
        if self.asked == CODE:
            return responses == ["123456"]
        if self.asked == NEW and len(responses[0]) >= 8:
            return True
        if self.asked != NEW and responses != ["pw"]:
            return False
        self.asked = NEW if AUTH == "change" else CODE
        return "", "", "", [(self.asked, False)]

    def validate_password(self, username, password):
        given(password)
        if TURN_AWAY and os.path.exists(TURN_AWAY):
            with open(TURN_AWAY) as f:
                how = f.read()
            if how == "hang":
                return asyncio.sleep(1000, False)
            if how == "cut":
                self.conn.abort()
            return False
        right = (ANY_USER or username == "test") and password == "pw"
        if right and AUTH == "both":
            self.first = self.partial = True
            return False
        return right


def sftp_class(rename_delay):
    class SFTP(asyncssh.SFTPServer):
        async def rename(self, oldpath, newpath):
            await asyncio.sleep(rename_delay)
            return super().rename(oldpath, newpath)

        async def posix_rename(self, oldpath, newpath):
            await asyncio.sleep(rename_delay)
            return super().posix_rename(oldpath, newpath)

    return SFTP


def demo_process(text):
    async def run(process):
        process.stdout.write(text)
        # Keep the session open (input is ignored) until the client leaves.
        await process.channel.wait_closed()

    return run


def load_screen(path):
    with open(path, encoding="utf-8") as f:
        return f.read().replace("\\e", "\x1b").replace("\n", "\r\n")


def screens_process(folder):
    async def run(process):
        user = process.get_extra_info("username")
        if user == "quit":
            # A shell that ends at once, as `exec zellij attach main` does
            # when there is no session "main".
            process.exit(1)
            return
        if user == "chatty":
            # A program that keeps printing (a build, a log being followed).
            try:
                while True:
                    process.stdout.write(".")
                    await asyncio.sleep(0.1)
            except Exception:
                return
        if user == "cut":
            # A box line (3 bytes) of which only 2 have arrived.
            process.channel.set_encoding(None)
            process.stdout.write(b"cut here\xe2\x94")
            await process.channel.wait_closed()
            return
        size = process.term_size
        print(f"SIZE {user} {size[0]} {size[1]}", flush=True)
        process.stdout.write(load_screen(f"{folder}/{user}.txt"))
        while True:
            try:
                data = await process.stdin.read(4096)
            except asyncssh.TerminalSizeChanged as change:
                print(f"SIZE {user} {change.width} {change.height}", flush=True)
                continue
            except (asyncssh.BreakReceived, asyncssh.SignalReceived):
                continue
            if not data:
                break
            print(f"INPUT {user} {data.encode().hex()}", flush=True)
        process.exit(0)

    return run


async def main(args):
    if args.plain_rename:
        handler = asyncssh.sftp.SFTPServerHandler
        handler._extensions = [e for e in handler._extensions if e[0] != b"posix-rename@openssh.com"]
    global AUTH, TURN_AWAY
    AUTH = args.auth
    TURN_AWAY = args.turn_away
    cls = sftp_class(args.rename_delay)
    key = asyncssh.generate_private_key("ssh-ed25519")
    extra = {}
    if args.demo or args.screens:
        global ANY_USER
        ANY_USER = True
        extra["encoding"] = "utf-8"
    if args.demo:
        extra["process_factory"] = demo_process(load_screen(args.demo))
    elif args.screens:
        extra["process_factory"] = screens_process(args.screens)
        extra["line_editor"] = False  # pass input on as typed, no echo
    if args.max_auth_tries:
        # A server that ends the connection after that many failed logins
        # (OpenSSH's MaxAuthTries).
        extra["max_auth_tries"] = args.max_auth_tries
    if args.kex:
        # A server that offers only this key exchange.
        extra["kex_algs"] = [args.kex]
    if args.login_timeout:
        # A server that gives up on a login left waiting (OpenSSH's
        # LoginGraceTime), quickly.
        extra["login_timeout"] = args.login_timeout
    server = await asyncssh.create_server(
        Server,
        "127.0.0.1",
        args.port,
        server_host_keys=[key],
        sftp_factory=lambda chan: cls(chan, chroot=args.root.encode()),
        **extra,
    )
    port = server.sockets[0].getsockname()[1]
    if args.demo or args.screens:
        public = key.export_public_key("openssh").decode().split()
        print(f"HOSTKEY {public[0]} {public[1]}", flush=True)
    print(f"PORT {port}", flush=True)
    await server.wait_closed()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root")
    parser.add_argument("--kex")
    parser.add_argument("--auth", choices=["password", "key", "code", "both", "asks", "change"], default="password")
    parser.add_argument("--turn-away")
    parser.add_argument("--login-timeout", type=float)
    parser.add_argument("--max-auth-tries", type=int)
    parser.add_argument("--plain-rename", action="store_true")
    parser.add_argument("--rename-delay", type=float, default=0)
    parser.add_argument("--demo")
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--screens")
    asyncio.run(main(parser.parse_args()))
