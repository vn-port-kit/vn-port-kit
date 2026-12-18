; 星降るアトリエ — demo scenario written in the KAG subset understood by the
; KiriKiri adapter (tools/vnkit/adapters/kirikiri.py). See docs/ADAPTERS.md.

@define id="ch_01" text="第一章　星の落ちる夜"
@define id="ch_02" text="第二章　星の調合"
@define id="ch_03" text="エピローグ　朝の光"
@define id="t_brew_title" text="星の調合"
@define id="t_brew_prompt" text="お鍋に入れる材料を選んでね"
@define id="t_brew_star" text="星のかけら"
@define id="t_brew_moon" text="月光のしずく"
@define id="t_brew_drop" text="朝つゆ"

*start
@chapter text="ch_01"
@bg storage="bg_atelier_night" trans="fade" time="700"
@bgm storage="bgm_starlight" loop="true" fadein="1400" vol="0.9"
@transition kind="fade_in" time="700"
夜の帳が下りた街はずれ。古びたアトリエの窓に、まだ明かりが灯っている。
@show char="mio" pose="smile" pos="center" layer="1" time="350"
#mio
[voice storage="v_mio_01"]「やっと来たね、[name]！ 今夜は星がよく降るよ」
@show char="mio" pose="surprised" pos="center" layer="1" time="180"
#mio
「見て、あの流れ星——！」
@se storage="se_shooting_star"
#
夜空を[ruby text="よこぎ"]横切[/ruby]る一筋の光。ガラス越しに、[ruby text="ほし"]星[/ruby]のかけらが机へ落ちた。
@show char="shiori" pose="calm" pos="right" layer="2" time="350"
#shiori
「相変わらず、落ち着きのない夜ね」
#mio
「栞先輩！ ちょうどいいところに。今から『星の調合』をしようと思ってたんだ」
#shiori
「[name]、あなたも手伝うの？」
[link target="*opt_help"]「もちろん、手伝うよ」[/link]
[link target="*opt_watch"]「まずはやり方を見せて」[/link]

*opt_help
#mio
「ありがとう！ それじゃあ、一緒にやろう」
@set var="mood" op="+=" value="1"
@jump target="*brew"

*opt_watch
#shiori
「ふふ、慎重なのね。見ているだけでもいいわ」
@jump target="*brew"

*brew
@chapter text="ch_02"
@show char="mio" pose="smile" pos="center" layer="1" time="220"
#mio
「このお鍋に、星のかけらを入れるんだよ。どの材料を使う？」
@plugin id="star_brew" var="brew_score" title="t_brew_title" prompt="t_brew_prompt" options="t_brew_star,t_brew_moon,t_brew_drop" scores="2,1,0" fallback="1"
@if exp="f.brew_score >= 2"
#mio
「わあ、きれい！ 完璧な星の雫だよ！」
@set var="brew_ok" op="=" value="true"
@else
#mio
「うーん、ちょっと濁っちゃったけど……まあ、いっか！」
@endif
#shiori
「……悪くない出来[w time="400"]ね」
@hide char="shiori" time="250"
@call target="*starlight"
@cg storage="cg_ending" trans="fade" time="800"
@hideall
#
机の上の雫が、静かにまたたきはじめた。
#mio
「また明日も来てね、[name]！ 約束だよ」
@jump target="*start" storage="epilogue.ks"

*starlight
#
小さな雫が、星の光を吸い込んでいく。
@wait time="350"
@return
