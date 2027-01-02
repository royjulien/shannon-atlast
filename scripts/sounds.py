#!/usr/bin/env python3
"""Makes Resources/Sounds, the sounds to pick from in Settings (BellSound) beside Done.wav, which done-sound.py makes.
Each is made from nothing but math, so there's no license to keep. Needs numpy, and ffmpeg to make them equally loud."""
import subprocess, re, wave
import numpy as np

R = 44100
rng = np.random.default_rng(7)

def T(d): return np.arange(int(R * d)) / R
def ease(s, a): r = np.clip(s / a, 0, 1); return r * r * (3 - 2 * r)
def struck(f, d, parts, attack=.003):
    s = T(d); return ease(s, attack) * sum(a * np.sin(2*np.pi*f*k*s + p) * np.exp(-s/x) for k, a, x, p in [(q + (0,))[:4] for q in parts])
def puff(d, lo, hi, fade):  # filtered noise, the touch of a mallet or finger
    n = rng.standard_normal(int(R*d)); F = np.fft.rfft(n); fr = np.fft.rfftfreq(len(n), 1/R)
    F *= np.exp(-((np.log2(np.maximum(fr, 1)) - np.log2((lo*hi)**.5)) / (np.log2(hi/lo)/2))**2)
    n = np.fft.irfft(F, len(n)); s = T(d); return n/np.abs(n).max() * np.exp(-s/fade) * ease(s, .001)
def lay(d, *items):
    out = np.zeros(int(R*d))
    for at, gain, x in items:
        i = int(at*R); n = min(len(x), len(out)-i); out[i:i+n] += gain*x[:n]
    return out
def room(x, wet, size=.5, dark=3500):
    s = T(size*3); n = rng.standard_normal(len(s)) * np.exp(-s/(size/2)) * ease(s, .012)
    F = np.fft.rfft(n) / (1 + (np.fft.rfftfreq(len(n), 1/R)/dark)**2); n = np.fft.irfft(F, len(n)); n /= np.sqrt((n**2).sum())
    L = len(x) + len(n); w = np.fft.irfft(np.fft.rfft(x, L) * np.fft.rfft(n, L), L)[:len(x)]
    return x + wet * w
def string(f, d, bright, hold, place=.28):
    """A plucked string: each harmonic by where it's plucked, higher ones gone sooner, slightly sharp as on real strings."""
    s = T(d); o = np.zeros_like(s)
    for k in range(1, 24):
        fk = f*k*np.sqrt(1 + .00012*k*k)
        if fk > 12000: break
        o += np.sin(np.pi*k*place)/k**bright * np.sin(2*np.pi*fk*s) * np.exp(-s*(1+.35*(k-1))/hold)
    return o * ease(s, .002)

def bell():
    p = [(1,.9,.75),(2.0,.55,.5),(2.41,.3,.34),(3.01,.35,.26),(4.5,.16,.12),(5.95,.1,.07),(.5,.25,.9)]
    return room(struck(1174.66, 2.2, p, .002), .12)
def bowl():
    f = 311.13; s = T(3.2)
    o = sum(a*np.exp(-s/x)*(np.sin(2*np.pi*f*k*s)+.8*np.sin(2*np.pi*(f*k+b)*s)) for k,a,x,b in [(1,1,1.15,1.7),(2.71,.42,.7,2.3),(5.1,.12,.3,3.1)])
    return o*ease(s,.018) + .25*np.pad(puff(.1,250,900,.02),(0,len(s)-int(R*.1)))
def wood():
    m = lambda f: lay(.8,(0,1,struck(f,.8,[(1,1,.17),(3.93,.28,.045),(9.2,.07,.014)],.002)),(0,.12,puff(.05,600,2500,.008)))
    return room(lay(1.3,(0,.8,m(523.25)),(.13,1,m(783.99))), .22, .35)
def thumb():
    k = lambda f: lay(1.3,(0,1,struck(f,1.3,[(1,1,.42),(2,.12,.2),(5.4,.13,.05),(6.3,.06,.03)],.002)),(0,.06,puff(.04,1500,5000,.006)))
    return room(lay(1.8,(0,.7,k(659.26)),(.085,.8,k(987.77)),(.17,1,k(1318.51))), .2, .4)
def drop():
    def d(a,b,l=.34):
        s=T(l); f=a+(b-a)*(1-np.exp(-s/.035)); return np.sin(2*np.pi*np.cumsum(f)/R)*np.exp(-s/.06)*ease(s,.004)
    return room(lay(1.2,(0,1,d(520,1150)),(.15,.55,d(760,1560))), .14, .35, 5000)
def glass():
    return room(struck(1864.66,1.5,[(1,1,.33),(2.32,.3,.16),(4.25,.13,.06),(6.63,.05,.03)],.0015), .25, .5, 6000)
def hum():
    d=1.5; s=T(d); glide=ease(s-.34,.22); f=220*2**((glide*5)/12)*(1+.004*np.sin(2*np.pi*5*s)*ease(s-.5,.4))
    ph=2*np.pi*np.cumsum(f)/R; o=np.zeros_like(s)
    for k in range(1,16):  # the shape of a mouth saying "oh"
        fk=f*k; g=1/(1+((fk-430)/110)**2)+.42/(1+((fk-820)/130)**2)+.05/(1+((fk-2600)/250)**2)
        o+=g/k**.6*np.sin(k*ph)
    env=ease(s,.09)*(1-.3*np.exp(-((s-.36)/.06)**2))*(1-ease(s-.72,.7))
    return room(o*env,.3,.5)
def piano():
    def n(f,d=2.3):
        s=T(d); o=sum(k**-2.1*np.sin(2*np.pi*f*k*np.sqrt(1+.0004*k*k)*s+k)*(.7*np.exp(-s*(1+.3*k)/.35)+.3*np.exp(-s*(1+.2*k)/1.1)) for k in range(1,9)); return o*ease(s,.008)
    th=puff(.06,120,500,.015)
    return room(lay(2.4,(0,.9,n(349.23)),(.02,.7,n(523.25)),(.045,.75,n(659.26)),(.25,.8,n(783.99)),(0,.06,th)), .3, .6, 2500)
def knock():
    k=lambda f:lay(.25,(0,1,struck(f,.25,[(1,1,.035),(2.57,.45,.018),(4.3,.2,.009)],.001)),(0,.3,puff(.04,500,3000,.006)))
    return room(lay(.7,(0,.75,k(430)),(.14,1,k(545))), .28, .22)
def harp():
    return room(lay(2.1,*[(i*.075,g,string(f,1.8,1.5,.62)) for i,(f,g) in enumerate([(392,.7),(493.88,.72),(587.33,.78),(783.99,.95)])]), .28, .6)

def musicbox():
    n=lambda f:struck(f,1.2,[(1,1,.38),(2,.1,.2),(3.02,.22,.13),(6.1,.07,.04)],.0015)
    return room(lay(1.9,*[(t,g,n(f)) for t,f,g in [(0,1046.5,.7),(.12,1318.51,.7),(.24,1567.98,.8),(.36,1318.51,.6),(.5,2093,.9)]]), .2, .45, 5500)
def bird():
    def c(a,b,e,l):
        s=T(l); u=s/l; f=a+(b-a)*np.sin(np.pi*u)**1.3+(e-a)*u
        return (np.sin(2*np.pi*np.cumsum(f)/R)+.08*np.sin(4*np.pi*np.cumsum(f)/R))*np.sin(np.pi*u)**.8
    return room(lay(1.1,(0,.7,c(2100,2900,2300,.09)),(.13,.8,c(2200,3100,2500,.09)),(.27,1,c(2000,3000,1800,.16))), .22, .5, 6000)
def pop():
    s=T(.16); f=260+620*(s/.16)**1.6
    return room(lay(.6,(0,1,np.sin(2*np.pi*np.cumsum(f)/R)*np.exp(-s/.045)*ease(s,.006)*(1-ease(s-.11,.05)))), .1, .2, 4000)
def vibes():
    n=lambda f:struck(f,2.4,[(1,1,.85),(4,.16,.22),(10,.03,.03)],.004)
    s=T(2.4); return room(lay(2.4,(0,.8,n(440)),(.0,.7,n(554.37)),(.18,.9,n(830.61)))*(1-.28*(.5-.5*np.cos(2*np.pi*5.2*s))), .22, .5, 4000)
def chimes():
    n=lambda f:struck(f,1.8,[(1,1,.6),(2.76,.3,.28),(5.4,.1,.1)],.002)
    return room(lay(2.3,*[(t,g,n(f)) for t,f,g in [(0,1174.66,.8),(.09,1567.98,.55),(.21,1318.51,.65),(.3,1975.53,.45),(.47,1760,.5),(.66,1174.66,.35)]]), .25, .7, 6000)
def bike():
    n=lambda g:lay(1.2,*[(i*.038,g*(.75+.25*(i%2)),struck(1975,1.1,[(1,.8,.3),(1.012,.5,.3),(2.63,.35,.14),(4.2,.1,.05)],.001)) for i in range(5)])
    return room(lay(1.5,(0,.8,n(1)),(.3,1,n(1))), .12, .3, 6000)
def synth():
    def pad(f,d):
        s=T(d); return sum(sum(np.exp(-((f*k/1100)**2))/k*np.sin(2*np.pi*f*k*c*s+k*c*9) for c in (.997,1,1.003)) for k in range(1,12))*ease(s,.06)*np.exp(-s/.5)
    return room(lay(1.9,(0,.8,pad(293.66,.9)),(0,.7,pad(440,.9)),(.24,.9,pad(392,1.6)),(.24,.8,pad(587.33,1.6))), .3, .7, 3000)
def whistle():
    s=T(.75); g=ease(s-.2,.07); f=987.77*2**(g*5/12)*(1+.006*np.sin(2*np.pi*5.5*s)*ease(s-.35,.2)); ph=2*np.pi*np.cumsum(f)/R
    env=ease(s,.035)*(1-.55*np.exp(-((s-.21)/.03)**2))*(1-ease(s-.5,.24))
    return room(lay(1.3,(0,1,(np.sin(ph)+.06*np.sin(2*ph))*env),(0,.05,puff(.7,900,2400,.4))), .25, .5, 4500)
def steel():
    def n(f): s=T(1.1); return ease(s,.004)*sum(a*np.sin(2*np.pi*f*k*s+1.2*np.exp(-s/.03)*(k==1))*np.exp(-s/x) for k,a,x in [(1,1,.3),(2.003,.65,.24),(3.01,.28,.13),(4.02,.16,.09),(5.1,.06,.05)])
    return room(lay(1.6,(0,.75,n(523.25)),(.12,.8,n(659.26)),(.24,1,n(783.99))), .2, .4, 4500)
def drum():
    def n(f,l=.5): s=T(l); return np.sin(2*np.pi*np.cumsum(f*(1+.35*np.exp(-s/.025)))/R)*np.exp(-s/.12)*ease(s,.003)+.35*np.sin(2*np.pi*f*2.14*s)*np.exp(-s/.05)
    return room(lay(.95,(0,.8,n(196)),(0,.12,puff(.05,300,1600,.01)),(.17,1,n(261.63)),(.17,.14,puff(.05,300,1600,.01))), .2, .3, 2500)

SET=[("Bell",bell),("Bowl",bowl),("Marimba",wood),("Thumb piano",thumb),("Drop",drop),("Glass",glass),("Hum",hum),("Piano",piano),("Knock",knock),("Harp",harp),("Music box",musicbox),("Bird",bird),("Pop",pop),("Vibraphone",vibes),("Wind chimes",chimes),("Bike bell",bike),("Synth",synth),("Whistle",whistle),("Steel drum",steel),("Hand drum",drum)]
def save(path,x):
    with wave.open(path, "wb") as f:
        f.setnchannels(1);f.setsampwidth(2);f.setframerate(R);f.writeframes((np.clip(x,-1,1)*32767).astype("<i2").tobytes())
def loud(path):  # the loudest 0.4 s, as ears weigh it; silence after it so short ones count too
    t=subprocess.run(["ffmpeg","-hide_banner","-i",path,"-af","apad=pad_dur=1,ebur128","-f","null","-"],capture_output=True,text=True).stderr
    return max(float(m) for m in re.findall(r"M:\s*(-?\d+\.?\d*)",t))

goal = loud("Resources/Done.wav")
for name, make in SET:
    x = make()
    s, last = np.arange(len(x))/R, .25 if len(x) > .8*R else .1
    x *= 1 - ease(s - (s[-1] - last), last)  # ends in silence
    x /= np.abs(x).max()
    path, gain = f"Resources/Sounds/{name.title().replace(' ', '')}.wav", .3
    for _ in range(3):
        save(path, x*gain)
        gain = min(gain * 10**((goal - loud(path))/20), .84)
    save(path, x*gain)
    print(f"{name:12} {len(x)/R:.2f} s, loudest {loud(path):.1f}, peak {gain:.2f}")
