---
expect:
  action: [list, search, get, recommend]
---

{"note":"Test catalog (mock). Same data is returned for list/search/get/recommend.","items":[
{"id":"wan3_0","name":"Wan 3.0","provider_name":"Wan","output_type":"video","description":"Wan 3.0 text-to-video, first/last frame video, and multimodal reference-to-video with native audio","parameters":[{"name":"duration","type":"number","min":2,"max":30,"default":5},{"name":"resolution","type":"string","options":["480p","720p","1080p"],"default":"720p"},{"name":"generate_audio","type":"bool","default":true}],"medias":[{"name":"medias","type":"image","roles":["start_image","end_image","image_references","video_references","audio_references"]}],"aspect_ratios":["auto","16:9","9:16","1:1","4:3","3:4"]},
{"id":"kling3_0","name":"Kling 3.0","provider_name":"Kling","output_type":"video","description":"Multi-shot video with native audio and image references","parameters":[{"name":"duration","type":"number","options":[5,10],"default":5},{"name":"resolution","type":"string","options":["720p","1080p"],"default":"720p"},{"name":"generate_audio","type":"bool","default":true}],"medias":[{"name":"medias","type":"image","roles":["start_image","image_references"]}],"aspect_ratios":["16:9","9:16","1:1"]},
{"id":"seedance_2_5","name":"Seedance 2.5","provider_name":"ByteDance","output_type":"video","description":"General-purpose video with reference images","parameters":[{"name":"duration","type":"number","min":4,"max":12,"default":5},{"name":"resolution","type":"string","options":["480p","720p","1080p"],"default":"720p"}],"medias":[{"name":"medias","type":"image","roles":["image_references"]}],"aspect_ratios":["16:9","9:16","1:1"]}
]}
