; 星降るアトリエ — epilogue, reached with `@jump target="*start" storage="epilogue.ks"`.

*start
@chapter text="ch_03"
@cg_hide trans="fade" time="600"
@bg storage="bg_atelier_morning" trans="fade" time="900"
@bgm storage="bgm_morning" loop="true" fadein="1200" vol="0.85"
@transition kind="fade_in" time="700"
翌朝——。アトリエの窓から、やわらかな朝の光が差し込んでいた。
@if exp="f.brew_score >= 2"
机の上には、昨夜の星の雫が金色に輝いている。
@else
昨夜の雫は、ほんのり曇ったまま朝の光を浴びている。
@endif
@show char="mio" pose="smile" pos="center" layer="1" time="350"
#mio
「おはよう、[name]！ 今日も星を集めにいこう！」
@transition kind="fade_out" time="700"
@wait time="300"
#
―― 星降るアトリエ ・ おわり ――
@bgm_stop fadeout="1400"
@end
