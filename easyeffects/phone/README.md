# Phone presets (Wavelet, Android)

`* Wavelet.txt` import in Wavelet: connect the headphones, start a song, then AutoEq → Import.
Wavelet accepts only AutoEq's exact 127 frequencies, so the `* GraphicEQ.txt` files
(other equalizers) are rejected there.

In use with the Fairbuds 2: **`fairbuds-phone-v4 Wavelet.txt`**

| Wavelet setting | Value |
|---|---|
| Attenuator | -5 dB, automatic off |
| Limiter | attack 1 ms, release 60 ms, ratio 10:1, threshold -2 dB, gain 0 |
| Channel balance | 0 on both sides, or off |
| Phone's own EQ, Dolby Atmos | off |

The Attenuator is needed: on import Wavelet moves the mids to about 0 dB, so the bass
and top boosts go over full scale and clip.

| File | Sound |
|---|---|
| `fairbuds-stable-v2` | same curve as the laptop preset; too loud and sharp on the phone |
| `fairbuds-phone-v1` | v2 with 5 dB less deep bass |
| `fairbuds-phone-v3` | bass halfway between those two, 2.5 dB less from 4.5 kHz up; bass drowned the instruments |
| `fairbuds-phone-v4` | v3 with 1.5 dB less deep bass, and instruments up: 1.5 dB at 230-650 Hz, 2 dB at 1.9-3.6 kHz |
