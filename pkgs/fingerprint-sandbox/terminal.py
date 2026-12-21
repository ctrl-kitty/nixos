import re
import unicodedata


class TerminalOutput:
    # Rendering and line editing only. Requests for terminal replies and
    # strings for titles, clipboard, or terminal-specific actions stay guest-side.
    cursor_and_style = re.compile(r"[0-9;:]{0,48}[ABCDEFGHJKLMPSTXZ`adfgmsu]")
    private_modes = re.compile(r"\?(?:1|7|25|47|1047|1049|2004)[hl]")

    def __init__(self, interactive):
        self.interactive = interactive
        self.state = "text"
        self.parameters = ""

    def filter(self, value):
        output = []
        for char in value:
            if self.state == "text":
                if char == "\x1b":
                    self.state = "escape"
                elif char == "\x9b":
                    self.state = "csi"
                elif char in "\x90\x98\x9d\x9e\x9f":
                    self.state = "string"
                elif (char in "\n\t" or self.interactive and char in "\r\b"
                      or unicodedata.category(char) not in {"Cc", "Cf"}):
                    output.append(char)
            elif self.state == "escape":
                if char == "[":
                    self.state = "csi"
                elif char in "]PX^_":
                    self.state = "string"
                elif " " <= char <= "/":
                    self.state = "escape-intermediate"
                elif char != "\x1b":
                    self.state = "text"
                    if self.interactive and char in "78":
                        output.append("\x1b" + char)
            elif self.state == "escape-intermediate":
                if char == "\x1b":
                    self.state = "escape"
                elif "0" <= char <= "~":
                    self.state = "text"
            elif self.state == "csi":
                if "@" <= char <= "~":
                    sequence = self.parameters + char
                    if self.interactive and (
                        self.cursor_and_style.fullmatch(sequence) or self.private_modes.fullmatch(sequence)
                    ):
                        output.append("\x1b[" + sequence)
                    self.state = "text"
                    self.parameters = ""
                elif char == "\x1b":
                    self.state = "escape"
                    self.parameters = ""
                elif len(self.parameters) < 49:
                    self.parameters += char
            elif char in "\x07\x9c" or self.state == "string-escape" and char == "\\":
                self.state = "text"
            else:
                self.state = "string-escape" if char == "\x1b" else "string"
        return "".join(output)
