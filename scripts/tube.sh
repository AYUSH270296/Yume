# Makes a finished video as a stream with separate sound, the way YouTube does for Apple devices, out of pic.mp4 and snd.mp4.
# Its sharpest version is in a format that iPhones do not decode in hardware; a player that takes it shows no picture.
ffmpeg -loglevel error -y -i pic.mp4 -c copy -f hls -hls_time 5 -hls_playlist_type vod -hls_segment_filename 'tube-v%d.ts' tube-v.m3u8
ffmpeg -loglevel error -y -i snd.mp4 -c copy -f hls -hls_time 5 -hls_playlist_type vod -hls_segment_filename 'tube-a%d.ts' tube-a.m3u8
ffmpeg -loglevel error -y -f lavfi -i color=red:s=3840x2160:r=2 -t 40 -c:v libvpx-vp9 -deadline realtime -cpu-used 8 -g 10 -f hls -hls_time 5 -hls_playlist_type vod -hls_segment_type fmp4 -hls_fmp4_init_filename tube-x.mp4 -hls_segment_filename 'tube-x%d.m4s' tube-x.m3u8
cat > tube.m3u8 <<'M'
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-INDEPENDENT-SEGMENTS
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="140",NAME="Translated",LANGUAGE="en",DEFAULT=NO,AUTOSELECT=YES,URI="missing.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="140",NAME="Original",LANGUAGE="ja",DEFAULT=YES,AUTOSELECT=YES,URI="tube-a.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=700000,CODECS="avc1.640015,mp4a.40.2",RESOLUTION=480x360,AUDIO="140"
tube-v.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=9000000,CODECS="vp09.00.51.08,mp4a.40.2",RESOLUTION=3840x2160,AUDIO="140"
tube-x.m3u8
M
