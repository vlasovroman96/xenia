module hw.xfree86.ddc.cea;

struct CEABody {
    ubyte tag;
    ubyte rev;
    ubyte dt_offset;
    ubyte flags;
    CEADataBlock data_collection;
}

struct CEADataBlock {
    ubyte len : 5;
    ubyte tag : 3;
    union _U {
        CEAVideoBlock video;
        cea_audio_block audio;
        CEAVendorBlock vendor;
        CEASpeakerBlock speaker;
    }_U u;
}
struct CEASpeakerBlock {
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

struct CEAVendorHDMIBlock {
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

struct CEAVendorBlock {
    ubyte[3] ieee_id;
    union  {
        CEAVendorHDMIBlock hdmi;
        /* any other vendor blocks we know about */
    }
}

struct CEAVideoBlock {
    ubyte video_code;
}

struct cea_audio_block_descriptor {
    ubyte[3] audio_code;
}

struct cea_audio_block {
    cea_audio_block_descriptor[10] descriptor;
}


