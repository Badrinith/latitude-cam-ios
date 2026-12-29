# zsh shoot.sh <simulator> <outdir> [-wide] : the app's own screens, fed the photographs in photos/, for the store images.
# Needs a debug build installed. DISP=3 is the open Duo; -wide feeds it the wide crops.
U=$1; O=$2; T=$3; P=${0:A:h}/photos; mkdir -p $O
xcrun simctl status_bar $U override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3
B=com.latitude.cam.two; K=$(mktemp); D=$(xcrun simctl get_app_container $U $B data)/Library/Preferences/$B; xcrun simctl terminate $U $B 2>/dev/null
xcrun simctl spawn $U defaults export $D - > $K   # the simulator's own settings, put back at the end
xcrun simctl spawn $U defaults delete $D 2>/dev/null; xcrun simctl spawn $U defaults write $D latitude2.tour2 -bool true
F="LAT2_NO_SPLASH=1 LAT2_SCREEN=camera LAT2_FEED=synthetic LAT2_APERTURE=1 LAT2_FEED_IMAGE=$P"
G="LAT2_NO_SPLASH=1 LAT2_DEMO_STOCKS=petal-160:boulevard-160 LAT2_DEMO_PHOTOS=$P/crow.jpg:$P/theatre.jpg:$P/coast.jpg:$P/house.jpg:$P/birds.jpg:$P/surf.jpg:$P/bay.jpg:$P/peacock.jpg:$P/rose.jpg"
typeset -A E=(
  first "$F/birds$T.jpg LAT2_DEMO_FILM=onyx-100 LAT2_FILM=shot"
  viewfinder "$F/birds$T.jpg LAT2_DEMO_FILM=onyx-100"
  films "$F/house$T.jpg LAT2_DEMO_FILM=canyon-50 LAT2_FILM=glass"
  luts "$F/rose$T.jpg LAT2_DEMO_FILM=afterglow LAT2_FILM=film"
  controls "$F/coast$T.jpg LAT2_DEMO_FILM=canyon-50 LAT2_FILM=shutter"
  video "$F/surf$T.jpg LAT2_DEMO_FILM=marquee-250 LAT2_FILM=rolling"
  night "$F/theatre$T.jpg LAT2_DEMO_FILM=neon-500"
  editor "$G LAT2_SCREEN=editor LAT2_EDITOR=light-Curve"
  roll "$G LAT2_SCREEN=gallery LAT2_GALLERY=roll"
)
for n in first ${=ONLY:-viewfinder films luts controls video night editor roll}; do   # first: a shot, so the last-photo key shows a real frame
  ( for e in ${=E[$n]}; do export SIMCTL_CHILD_$e; done
    xcrun simctl launch --terminate-running-process $U com.latitude.cam.two >/dev/null; sleep ${W:-9}
    xcrun simctl io $U screenshot ${DISP:+--display=$DISP} $O/$n.png >/dev/null 2>&1; echo $n )
done
xcrun simctl terminate $U $B; xcrun simctl spawn $U defaults import $D - < $K; rm $K
