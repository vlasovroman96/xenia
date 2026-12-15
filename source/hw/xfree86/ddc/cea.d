module hw.xfree86.ddc.cea;

struct cea_speaker_block {
    ubyte FLR : 1;
    ubyte LFE : 1;
    ubyte FC : 1;
    ubyte RLR : 1;
    ubyte RC : 1;
    ubyte FLRC : 1;
    ubyte RLRC : 1;
    ubyte FLRW : 1;
    ubyte FLRH : 1;
    ubyte TC : 1;
    ubyte FCH : 1;
    ubyte Resv : 5;
    ubyte ResvByte;
}

struct cea_vendor_block_hdmi {
    ubyte portB : 4;
    ubyte portA : 4;
    ubyte portD : 4;
    ubyte portC : 4;
    ubyte support_flags;
    ubyte max_tmds_clock;
    ubyte latency_present;
    ubyte video_latency;
    ubyte audio_latency;
    ubyte interlaced_video_latency;
    ubyte interlaced_audio_latency;
}

struct cea_vendor_block {
    ubyte[3] ieee_id;
    union  {
        cea_vendor_block_hdmi hdmi;
        /* any other vendor blocks we know about */
    }
}

struct cea_video_block {
    ubyte video_code;
}

struct cea_audio_block_descriptor {
    ubyte[3] audio_code;
}

struct cea_audio_block {
    cea_audio_block_descriptor[10] descriptor;
}

struct cea_data_block {
    ubyte len : 5;
    ubyte tag : 3;
    union _U {
        cea_video_block video;
        cea_audio_block audio;
        cea_vendor_block vendor;
        cea_speaker_block speaker;
    }_U u;
}
