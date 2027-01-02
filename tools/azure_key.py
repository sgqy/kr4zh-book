#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# ///
# SPDX-License-Identifier: MIT
"""把 Azure 语音资源的两个密钥、区域和终结点存进 Windows 凭据管理器，给合成语音的脚本用：

    uv run tools/azure_key.py            逐项复制、存入，再看密钥能不能用。换了资源就再运行一次，旧的会盖掉
    uv run tools/azure_key.py --check    看存了哪几项，密钥能不能用
    uv run tools/azure_key.py --delete   删掉存的这几项

每一项都直接从剪贴板取，不用粘贴。密钥不显示，也不写进文件。这个 Windows 账户里的程序都能取到它，别的账户取不到。
“能不能用”是向 Azure 要一份声音列表，不合成语音，不计费。

别的脚本这样取：from azure_key import load，然后 load("key1")、load("region")。没存过的得到 None。
macOS 和 Linux 上没有凭据管理器，load 改从环境变量 AZURE_SPEECH_KEY1 和 AZURE_SPEECH_REGION 取，不用运行这个脚本。
"""
import ctypes
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from ctypes import wintypes as w

WINDOWS = sys.platform == "win32"
PREFIX = "kr4zh-book/azure-speech/"
KEY = r"[0-9A-Za-z+/=_-]{32,200}"
ITEMS = {  # 名字: (网页上的叫法, 格式, 能不能跳过)
    "key1": ("密钥 1（KEY 1）", KEY, False),
    "key2": ("密钥 2（KEY 2）", KEY, True),
    "region": ("位置/区域（Location/Region）", r"[a-z]{4,}[0-9]?", False),
    "endpoint": ("终结点（Endpoint）", r"https://[0-9A-Za-z.-]+\.(microsoft|azure)\.(com|cn|us)(/\S*)?", True),
}
GENERIC, LOCAL_MACHINE, NOT_FOUND, UNICODETEXT = 1, 2, 1168, 13


class Credential(ctypes.Structure):
    _fields_ = [("Flags", w.DWORD), ("Type", w.DWORD), ("TargetName", w.LPWSTR), ("Comment", w.LPWSTR),
                ("LastWritten", w.FILETIME), ("BlobSize", w.DWORD), ("Blob", ctypes.c_void_p), ("Persist", w.DWORD),
                ("AttributeCount", w.DWORD), ("Attributes", ctypes.c_void_p), ("TargetAlias", w.LPWSTR), ("UserName", w.LPWSTR)]


if WINDOWS:
    advapi32, user32, kernel32 = (ctypes.WinDLL(n, use_last_error=True) for n in ("advapi32", "user32", "kernel32"))
    for function, result, arguments in (
        (advapi32.CredWriteW, w.BOOL, [ctypes.POINTER(Credential), w.DWORD]),
        (advapi32.CredReadW, w.BOOL, [w.LPCWSTR, w.DWORD, w.DWORD, ctypes.POINTER(ctypes.POINTER(Credential))]),
        (advapi32.CredDeleteW, w.BOOL, [w.LPCWSTR, w.DWORD, w.DWORD]),
        (advapi32.CredFree, None, [ctypes.c_void_p]),
        (user32.OpenClipboard, w.BOOL, [w.HWND]),
        (user32.GetClipboardData, w.HANDLE, [w.UINT]),
        (kernel32.GlobalLock, w.LPVOID, [w.HGLOBAL]),
        (kernel32.GlobalUnlock, w.BOOL, [w.HGLOBAL]),
    ):
        function.restype, function.argtypes = result, arguments


def store(name: str, value: str) -> None:
    raw = value.encode("utf-16-le")
    blob = ctypes.create_string_buffer(raw, len(raw))
    item = Credential(Type=GENERIC, TargetName=PREFIX + name, BlobSize=len(raw), Blob=ctypes.addressof(blob),
                      Persist=LOCAL_MACHINE, UserName=name)
    if not advapi32.CredWriteW(ctypes.byref(item), 0):
        raise ctypes.WinError(ctypes.get_last_error())


def load(name: str) -> str | None:
    if not WINDOWS:
        return os.environ.get(f"AZURE_SPEECH_{name.upper()}")
    found = ctypes.POINTER(Credential)()
    if not advapi32.CredReadW(PREFIX + name, GENERIC, 0, ctypes.byref(found)):
        if ctypes.get_last_error() == NOT_FOUND:
            return None
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        return ctypes.string_at(found.contents.Blob, found.contents.BlobSize).decode("utf-16-le")
    finally:
        advapi32.CredFree(found)


def delete(name: str) -> bool:
    if advapi32.CredDeleteW(PREFIX + name, GENERIC, 0):
        return True
    if ctypes.get_last_error() == NOT_FOUND:
        return False
    raise ctypes.WinError(ctypes.get_last_error())


def clipboard(clear_if: tuple[str, ...] = ()) -> str:
    """取剪贴板里的文字。正好是 clear_if 里的一项时，顺便清空"""
    for _ in range(40):  # 别的程序正在用，就等一下
        if user32.OpenClipboard(None):
            break
        time.sleep(0.05)
    else:
        raise OSError("剪贴板一直被别的程序占用")
    try:
        handle = user32.GetClipboardData(UNICODETEXT)
        pointer = handle and kernel32.GlobalLock(handle)
        text = ""
        if pointer:
            text = ctypes.wstring_at(pointer).strip()
            kernel32.GlobalUnlock(handle)
        if text in clear_if:
            user32.EmptyClipboard()
        return text
    finally:
        user32.CloseClipboard()


def ask(name: str, taken: dict[str, str]) -> str | None:
    label, shape, optional = ITEMS[name]
    while True:
        answer = input(f"复制{label}，回到这里按回车" + ("，没有这一项就输入 n 再按：" if optional else "："))
        if optional and answer.strip().lower() == "n":
            return None
        text = clipboard()
        if name == "region":
            text = text.replace(" ", "").lower()  # East US 也认
        if text in taken.values():
            print("  还是上一项的内容，再复制一次。")
        elif not re.fullmatch(shape, text):
            print("  剪贴板里的内容不像这一项，再复制一次。")
        else:
            same = "，和以前存的一样" if text == load(name) else ""
            print((f"  收到，{len(text)} 个字符" if name.startswith("key") else f"  收到：{text}") + same)
            return text


def voices(key: str, region: str) -> list[str]:
    request = urllib.request.Request(f"https://{region}.tts.speech.microsoft.com/cognitiveservices/voices/list")
    request.add_unredirected_header("Ocp-Apim-Subscription-Key", key)  # 万一跳转到别的网站，密钥不跟着去
    with urllib.request.urlopen(request, timeout=20) as reply:
        return [v["ShortName"] for v in json.load(reply) if v["Locale"] == "ko-KR"]


def check() -> bool:
    saved = {name: load(name) for name in ITEMS}
    for name, value in saved.items():
        print(f"{ITEMS[name][0]}：" + ("没有存" if value is None else f"已存，{len(value)} 个字符" if name.startswith("key") else value))
    if not saved["key1"] or not saved["region"]:
        print("密钥 1 和区域都要有才能用。")
        return False
    korean = None
    for name in ("key1", "key2"):
        if not saved[name]:
            continue
        label = ITEMS[name][0]
        try:
            korean = voices(saved[name], saved["region"])
            print(f"{label}能用。")
        except urllib.error.HTTPError as error:
            print(f"{label}用不了：" + ("密钥不对，或者和区域对不上。" if error.code in (401, 403) else f"Azure 返回 {error.code}。"))
            return False
        except OSError as error:
            print(f"连不上 Azure：{getattr(error, 'reason', error)}")
            return False
    big = [v.removeprefix("ko-KR-") for v in korean if ":" in v]
    print(f"这个区域有 {len(korean)} 个韩语声音，大模型的有 {len(big)} 个" + (f"：{'、'.join(big)}" if big else "") + "。")
    return True


def main() -> bool:
    if not WINDOWS:
        sys.exit("这个脚本只能在 Windows 上用。在别的系统上，把密钥和区域放进环境变量 AZURE_SPEECH_KEY1 和 AZURE_SPEECH_REGION。")
    if sys.argv[1:] == ["--check"]:
        return check()
    if sys.argv[1:] == ["--delete"]:
        print(f"删掉了 {sum(delete(name) for name in ITEMS)} 项。")
        return True
    if sys.argv[1:]:
        print(__doc__)
        return False
    print("先在 Azure 网页上打开这个语音资源的“密钥和终结点”。\n")
    taken: dict[str, str] = {}
    try:
        for name in ITEMS:
            if value := ask(name, taken):
                taken[name] = value
    except (KeyboardInterrupt, EOFError):
        print("\n停下了，什么都没存。")
        return False
    for name in ITEMS:
        if name in taken:
            store(name, taken[name])
        else:
            delete(name)  # 这次跳过的，以前存过也不留
    clipboard(clear_if=tuple(taken.values()))
    print(f"\n存好了，在凭据管理器的“Windows 凭据”里，名字以 {PREFIX} 开头。\n")
    return check()


if __name__ == "__main__":
    if not sys.stdout.isatty():
        sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(0 if main() else 1)
