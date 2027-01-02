# Makes short channels in the kinds of picture and sound that television uses. Usage: source channels.sh; they land in tv/
channel() { # name, then ffmpeg options for picture and sound
  local n=$1; shift; mkdir -p "tv/$n"
  ffmpeg -loglevel error -y -f lavfi -i testsrc2=s=1280x720:r=25 -f lavfi -i "sine=440:r=48000" -t 40 "$@" -g 50 -pix_fmt yuv420p -ac 2 -f segment -segment_time 4 -segment_format mpegts "tv/$n/%d.ts"
}
channel h264 -c:v libx264 -preset ultrafast -c:a aac
channel interlaced -vf "scale=1440:1080,setsar=4/3,interlace" -c:v libx264 -preset ultrafast -flags +ildct+ilme -c:a aac
channel hevc -c:v libx265 -preset ultrafast -x265-params log-level=error -c:a aac
channel mpeg2 -c:v mpeg2video -b:v 6M -c:a aac
channel mp2sound -c:v libx264 -preset ultrafast -c:a mp2
