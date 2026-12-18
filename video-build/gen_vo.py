#!/usr/bin/env python3
"""Generate the Zaku VO takes (one file per beat) with edge-tts."""
import asyncio
import pathlib

import edge_tts

OUT = pathlib.Path(__file__).parent / "audio" / "vo"
OUT.mkdir(parents=True, exist_ok=True)

VOICE = "en-NG-AbeoNeural"   # Nigerian English, measured read
ALT_VOICE = "en-US-AndrewNeural"  # neutral alt for comparison (line 1 only)
RATE = "-4%"                 # slightly measured

LINES = {
    "01-hook": "On a public order book, your price isn't a secret. It's an invitation.",
    "02-problem": "Scammers and front-runners read the same screen you do. Traders lose because their intent was never hidden.",
    "03-seal": "Zaku seals the quote before it ever touches the chain. Side, price, size, encrypted in the browser. The chain only ever holds ciphertext.",
    "04-agent": "Your agent can relay a quote, it cannot alter one. The terms are locked to your signature. Change one byte, and the mandate dies.",
    "05-match": "Matching runs on ciphertext itself. The fill price is revealed to exactly two wallets. The pair.",
    "06-observer": "Anyone can watch the chain. Addresses, timing, events, and not one number. Watch a stranger try to read the fill. Denied.",
    "07-settle": "Even settlement never speaks in amounts. The money moves as a ciphertext. No plaintext number, in any transaction.",
    "08-honesty": "What still leaks: who traded, and when. We say that plainly. Privacy you can verify, not privacy you are promised.",
    "09-end": "Zaku. Built on Zama Protocol. Live on BSC testnet. Testnet funds only.",
}


async def gen(name: str, text: str, voice: str) -> None:
    path = OUT / f"{name}.mp3"
    await edge_tts.Communicate(text, voice, rate=RATE).save(str(path))
    print(f"{name}: {path.stat().st_size} bytes  [{voice}]")


async def main() -> None:
    for name, text in LINES.items():
        await gen(name, text, VOICE)
    await gen("01-hook-alt", LINES["01-hook"], ALT_VOICE)


asyncio.run(main())
