#!/usr/bin/env python3
"""Decide whether a shell command is allowed in a pull request mode.

Usage: check_pr_command.py MODE < command

Prints the reason and exits 2 when the command is blocked; otherwise exits 0.

The command is split into words the way a shell would, so text that merely
mentions `gh pr create` (a commit message, a heredoc, an echo) is not mistaken
for running it. This steers well-meaning sessions; it is not a sandbox.

Must run on the Python 3.9 that ships with macOS.
"""

import os
import re
import sys

MODES = ("none", "manual", "draft", "auto")

# Stands in for the output of $(...) or `...`, which can't be known here.
UNKNOWN = "�"


# --- Splitting a command line into simple commands -------------------------


class Parser:
    """Collects every simple command in `text` into `commands`.

    Each command is a list of words with quoting removed. Commands inside
    substitutions and subshells are collected too.
    """

    def __init__(self, text):
        self.text = text.replace("\\\n", "")
        self.pos = 0
        self.commands = []

    def parse(self):
        while self.pos < len(self.text):
            self.parse_until_close()
        return self.commands

    def parse_until_close(self):
        """Parse commands up to an unmatched `)` or the end of the text."""
        text = self.text
        words = []
        heredocs = []  # (delimiter, strip_tabs) still waiting for a newline
        bodies = []

        def finish():
            nonlocal words, bodies
            if words:
                self.commands.append(words)
                if is_shell(words) and bodies:
                    self.commands.extend(Parser("\n".join(bodies)).parse())
            words, bodies = [], []

        while self.pos < len(text):
            char = text[self.pos]
            if char == "\n":
                self.pos += 1
                bodies += [self.read_heredoc(*doc) for doc in heredocs]
                heredocs = []
                finish()
            elif char in " \t\r":
                self.pos += 1
            elif char == "#":
                end = text.find("\n", self.pos)
                self.pos = len(text) if end < 0 else end
            elif char == ")":
                self.pos += 1
                break
            elif text.startswith("((", self.pos) and self.skip_arithmetic():
                pass
            elif char == "(":
                self.pos += 1
                self.parse_until_close()
            elif text.startswith("<<<", self.pos):
                self.pos += 3
                self.skip_blanks()
                bodies.append(self.read_word())
            elif text.startswith("<<", self.pos):
                self.pos += 2
                strip_tabs = text.startswith("-", self.pos)
                self.pos += strip_tabs
                self.skip_blanks()
                heredocs.append((self.read_word(), strip_tabs))
            elif text.startswith(("<(", ">("), self.pos):
                self.pos += 2
                self.parse_until_close()
                words.append(UNKNOWN)
            elif char in "<>" or text.startswith("&>", self.pos):
                self.skip_redirect()
            elif char in ";&|":
                self.pos += 1
                # A heredoc's body starts on the next line, after the rest of
                # this one, so only a newline can consume it.
                if not heredocs:
                    finish()
                elif words:
                    self.commands.append(words)
                    words = []
            else:
                start = self.pos
                word = self.read_word()
                followed_by_redirect = text[self.pos : self.pos + 1] in ("<", ">")
                if followed_by_redirect and text[start : self.pos].isdigit():
                    continue  # a file descriptor, as in 2>&1
                words.append(word)
        finish()

    def skip_blanks(self):
        while self.text[self.pos : self.pos + 1] in (" ", "\t"):
            self.pos += 1

    def skip_redirect(self):
        while self.pos < len(self.text) and self.text[self.pos] in "<>&|":
            self.pos += 1
        self.skip_blanks()
        self.read_word()

    def skip_arithmetic(self):
        """Skip `((...))` at the current position, if that is what it is."""
        depth = 0
        for i in range(self.pos, len(self.text)):
            if self.text[i] == "(":
                depth += 1
            elif self.text[i] == ")":
                depth -= 1
                if depth == 0:
                    if self.text[i - 1] != ")":
                        return False
                    self.pos = i + 1
                    return True
        return False

    def read_heredoc(self, delimiter, strip_tabs):
        lines = []
        while self.pos < len(self.text):
            end = self.text.find("\n", self.pos)
            end = len(self.text) if end < 0 else end
            line = self.text[self.pos : end]
            if strip_tabs:
                line = line.lstrip("\t")
            if line == delimiter:
                self.pos = min(end + 1, len(self.text))
                break
            # `EOF)"` on one line: shells accept it inside a substitution.
            if delimiter and line.startswith(delimiter + ")"):
                self.pos = self.text.index(delimiter, self.pos) + len(delimiter)
                break
            lines.append(line)
            self.pos = min(end + 1, len(self.text))
        return "\n".join(lines)

    def read_word(self):
        text = self.text
        out = []
        while self.pos < len(text):
            char = text[self.pos]
            if char in " \t\r\n;&|()<>":
                break
            if char == "'":
                out.append(self.read_single_quoted())
            elif char == '"':
                self.pos += 1
                out.append(self.read_double_quoted())
            elif char == "\\":
                out.append(text[self.pos + 1 : self.pos + 2])
                self.pos += 2
            elif text.startswith("$'", self.pos):
                out.append(self.read_ansi_quoted())
            elif text.startswith('$"', self.pos):
                self.pos += 2
                out.append(self.read_double_quoted())
            elif char in "$`":
                out.append(self.read_expansion())
            else:
                out.append(char)
                self.pos += 1
        return "".join(out)

    def read_single_quoted(self):
        end = self.text.find("'", self.pos + 1)
        end = len(self.text) if end < 0 else end
        value = self.text[self.pos + 1 : end]
        self.pos = end + 1
        return value

    def read_ansi_quoted(self):
        self.pos += 2
        out = []
        while self.pos < len(self.text) and self.text[self.pos] != "'":
            if self.text[self.pos] == "\\":
                self.pos += 1
            out.append(self.text[self.pos : self.pos + 1])
            self.pos += 1
        self.pos += 1
        return "".join(out)

    def read_double_quoted(self):
        out = []
        while self.pos < len(self.text):
            char = self.text[self.pos]
            if char == '"':
                self.pos += 1
                break
            if char == "\\":
                following = self.text[self.pos + 1 : self.pos + 2]
                out.append(following if following in '$`"\\' else char + following)
                self.pos += 2
            elif char in "$`":
                out.append(self.read_expansion())
            else:
                out.append(char)
                self.pos += 1
        return "".join(out)

    def read_expansion(self):
        text = self.text
        if text[self.pos] == "`":
            end = self.pos + 1
            while end < len(text) and text[end] != "`":
                end += 2 if text[end] == "\\" else 1
            inner = re.sub(r"\\([$`\\])", r"\1", text[self.pos + 1 : end])
            self.commands.extend(Parser(inner).parse())
            self.pos = end + 1
            return UNKNOWN
        if text.startswith("$((", self.pos):
            self.pos += 1
            if self.skip_arithmetic():
                return UNKNOWN
            self.pos -= 1
        if text.startswith("$(", self.pos):
            self.pos += 2
            self.parse_until_close()
            return UNKNOWN
        if text.startswith("${", self.pos):
            start = self.pos
            self.pos += 2
            while self.pos < len(text) and text[self.pos] != "}":
                if text[self.pos] == "\\":
                    self.pos += 2
                elif text[self.pos] in "$`":
                    self.read_expansion()
                else:
                    self.pos += 1
            self.pos += 1
            return text[start : self.pos]
        self.pos += 1
        return "$"


KEYWORDS = {"if", "then", "elif", "else", "while", "until", "do", "!", "{"}
WRAPPERS = {
    "caffeinate", "command", "env", "exec", "gtimeout", "nice", "nohup",
    "sudo", "time", "timeout", "xargs",
}  # fmt: skip
SHELLS = {"bash", "dash", "ksh", "sh", "zsh"}
ASSIGNMENT = re.compile(r"[A-Za-z_]\w*\+?=")


def unwrap(words):
    """Drop keywords, assignments and wrappers in front of the real command."""
    i = 0
    while i < len(words) and (words[i] in KEYWORDS or ASSIGNMENT.match(words[i])):
        i += 1
    words = words[i:]
    if words and os.path.basename(words[0]) in WRAPPERS:
        # Wrappers take options of their own; look past them for a command.
        for j, word in enumerate(words[1:], 1):
            if os.path.basename(word) in SHELLS | {"gh", "eval"}:
                return words[j:]
    return words


def is_shell(words):
    words = unwrap(words)
    return bool(words) and os.path.basename(words[0]) in SHELLS


def gh_commands(text, depth=0):
    """Yield the arguments of every `gh` invocation in a command line."""
    for words in Parser(text).parse():
        words = unwrap(words)
        if not words:
            continue
        name, args = os.path.basename(words[0]), words[1:]
        if name == "gh":
            yield args
        elif depth < 5 and name == "eval":
            yield from gh_commands(" ".join(args), depth + 1)
        elif depth < 5 and name in SHELLS:
            for i, arg in enumerate(args[:-1]):
                if re.fullmatch(r"-[a-z]*c[a-z]*", arg):
                    yield from gh_commands(args[i + 1], depth + 1)
                    break


# --- Reading gh's options --------------------------------------------------

# Options that take a value, with short names mapped to long ones. Anything
# else is treated as a switch.
PR_SHORT = {
    "B": "base", "F": "body-file", "H": "head", "R": "repo", "T": "template",
    "a": "assignee", "b": "body", "l": "label", "m": "milestone",
    "p": "project", "r": "reviewer", "t": "title",
}  # fmt: skip
PR_VALUES = set(PR_SHORT.values()) | {
    "add-assignee", "add-label", "add-project", "add-reviewer", "attach",
    "recover", "remove-assignee", "remove-label", "remove-project",
    "remove-reviewer",
}  # fmt: skip
PR_SWITCHES = {"d": "draft", "e": "editor", "f": "fill", "h": "help", "w": "web"}

API_SHORT = {
    "F": "field", "H": "header", "X": "method", "f": "raw-field", "p": "preview",
    "q": "jq", "t": "template",
}  # fmt: skip
API_VALUES = set(API_SHORT.values()) | {"cache", "hostname", "input"}
API_SWITCHES = {"h": "help", "i": "include"}


def parse_options(args, short_values, long_values, switches):
    """Return (positional arguments, {long name: [values]})."""
    positional, options = [], {}
    args = list(args)
    while args:
        arg = args.pop(0)
        if arg == "--":
            positional += args
            break
        if arg.startswith("--"):
            name, equals, value = arg[2:].partition("=")
            if not equals:
                takes_value = name in long_values
                value = (args.pop(0) if args else "") if takes_value else "true"
            options.setdefault(name, []).append(value)
        elif arg.startswith("-") and len(arg) > 1:
            cluster = arg[1:]
            while cluster:
                letter, cluster = cluster[0], cluster[1:]
                if letter in short_values:
                    if cluster:
                        value = cluster[1:] if cluster[0] == "=" else cluster
                    else:
                        value = args.pop(0) if args else ""
                    options.setdefault(short_values[letter], []).append(value)
                    break
                value = "true"
                if cluster.startswith("="):
                    value, cluster = cluster[1:], ""
                options.setdefault(switches.get(letter, letter), []).append(value)
        else:
            positional.append(arg)
    return positional, options


def is_on(options, name):
    value = options.get(name, ["false"])[-1]
    return value.lower() not in ("false", "f", "0")


def is_template(path):
    """Whether a path is the repository's own pull request template."""
    if path == "/dev/null":
        return True
    directory, filename = os.path.split(os.path.normpath(path))
    parent = os.path.basename(directory).lower()
    if parent == "pull_request_template":
        return True
    if os.path.splitext(filename)[0].lower() != "pull_request_template":
        return False
    return (
        parent in ("", ".github", "docs")
        or os.path.exists(os.path.join(directory, ".git"))
    )


# --- Rules -----------------------------------------------------------------

OPENS = "this opens a pull request"
NOT_DRAFT = "this opens a pull request that isn't a draft (add --draft)"
WRITES = "this writes the pull request description"
HIDDEN = (
    "--input could contain a pull request description; "
    "pass fields with -f instead"
)


def check_create(mode, options):
    if is_on(options, "help") or is_on(options, "dry-run"):
        return None
    if mode == "none":
        return OPENS
    if mode == "manual":
        if (
            any(options.get("body", []))
            or not all(is_template(path) for path in options.get("body-file", []))
            or "attach" in options
            or any(is_on(options, n) for n in ("editor", "fill", "fill-first", "fill-verbose"))
        ):
            return WRITES
    # --web only fills in GitHub's form, which the user submits.
    if not is_on(options, "draft") and not is_on(options, "web"):
        return NOT_DRAFT
    return None


def check_edit(mode, options):
    # Even an empty body is blocked: it would erase what the user wrote.
    if mode == "manual" and not is_on(options, "help"):
        if any(name in options for name in ("body", "body-file", "attach")):
            return WRITES
    return None


def check_api(mode, args):
    positional, options = parse_options(args, API_SHORT, API_VALUES, API_SWITCHES)
    if not positional:
        return None
    fields = {}
    for item in options.get("raw-field", []) + options.get("field", []):
        key, _, value = item.partition("=")
        fields[key] = value
    endpoint = re.sub(r"^https?://[^/]+/", "", positional[0])
    endpoint = endpoint.split("?")[0].strip("/")

    if endpoint == "graphql":
        return check_graphql(mode, fields)

    default_method = "POST" if fields or "input" in options else "GET"
    method = options.get("method", [default_method])[-1].upper()
    if method == "GET":
        return None

    creates = re.search(r"^(repos|repositories)/.+/pulls$", endpoint)
    edits = re.search(r"^(repos|repositories)/.+/pulls/[^/]+$", endpoint)
    if creates and mode == "none":
        return OPENS
    if (creates or edits) and mode == "manual":
        if "input" in options:
            return HIDDEN
        if "body" in fields:
            body = fields["body"]
            from_template = body.startswith("@") and is_template(body[1:])
            if edits or (body and not from_template):
                return WRITES
    if creates and fields.get("draft", "").lower() == "false":
        return "this opens a pull request that isn't a draft (use -F draft=true)"
    return None


def check_graphql(mode, fields):
    query = " ".join(fields.values())
    creates = re.search(r"\bcreatePullRequest\b", query)
    edits = re.search(r"\bupdatePullRequest\b", query)
    if creates and mode == "none":
        return OPENS
    if (creates or edits) and mode == "manual":
        if "body" in fields or re.search(r"\bbody\s*:", query):
            return WRITES
    if creates and re.search(r"\bdraft\s*:\s*false\b", query):
        return "this opens a pull request that isn't a draft (use draft: true)"
    return None


def check_gh(mode, args):
    if args[:1] == ["api"]:
        return check_api(mode, args[1:])
    positional, options = parse_options(args, PR_SHORT, PR_VALUES, PR_SWITCHES)
    if positional[:1] != ["pr"]:
        return None
    if positional[1:2] in (["create"], ["new"]):
        return check_create(mode, options)
    if positional[1:2] == ["edit"]:
        return check_edit(mode, options)
    return None


def check(mode, command):
    """Return why `command` is blocked in `mode`, or None if it is allowed."""
    if mode == "auto":
        return None
    for args in gh_commands(command):
        reason = check_gh(mode, args)
        if reason:
            return reason
    return None


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        sys.exit("usage: check_pr_command.py {%s} < command" % "|".join(MODES))
    reason = check(sys.argv[1], sys.stdin.buffer.read().decode("utf-8", "replace"))
    if reason:
        print(reason)
        sys.exit(2)


if __name__ == "__main__":
    main()
