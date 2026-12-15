module edid_priv;
@nogc nothrow:
extern(C): __gshared:
/*
 * edid.h: defines to parse an EDID block
 *
 * This file contains all information to interpret a standard EDIC block
 * transmitted by a display device via DDC (Display Data Channel). So far
 * there is no information to deal with optional EDID blocks.
 * DDC is a Trademark of VESA (Video Electronics Standard Association).
 *
 * Copyright 1998 by Egbert Eich <Egbert.Eich@Physik.TU-Darmstadt.DE>
 */

 
import hw.xfree86.common.edid;

/* read complete EDID record */
enum EDID1_LEN = 128;

struct EdidRec {
    /* header: 0x00 0xFF 0xFF 0xFF 0xFF 0xFF 0xFF 0x00  */
    ubyte[8] header;
    ubyte[2] manufacturer;
    ubyte[2] prodId_;
    ubyte[4] serial_;
    ubyte week_;
    ubyte year_;
    ubyte version_;
    ubyte revision;
    ubyte input;
    ubyte hSize;
    ubyte vSize;
    ubyte gamma_;
    ubyte feat;
    ubyte rgLow;
    ubyte bwLow;
    ubyte redX_;
    ubyte redY_;
    ubyte greenX_;
    ubyte greenY_;
    ubyte blueX_;
    ubyte blueY_;
    ubyte whiteX_;
    ubyte whiteY_;
    ubyte t1;
    ubyte t2;
    ubyte tManu;
    ubyte[2][8] stdTimings; 

    /* EDID Ver. >= 1.2 */
    /**
     * Returns true if the pointer is the start of a monitor descriptor block
     * instead of a detailed timing descriptor.
     *
     * Checking the reserved pad fields for zeroes fails on some monitors with
     * broken empty ASCII strings.  Only the first two bytes are reliable.
     */
    union DetBlock {
        ubyte[18] md;
        ubyte[18] dt;
@nogc nothrow:
        MonitorDescType getMonitorDescType() => cast(MonitorDescType)md[3];
        bool isMonitorDesc() => (md[0] == 0) && (md[1] == 0);
        int pixelClock() => (md[0] + (md[1] << 8)) * 10_000;
        int hActive() => md[2] + ((md[4] & 0xF0) << 4);
        int hBlank() => md[3] + ((md[4] & 0x0F) << 8);
        int vActive() => md[5] + ((md[7] & 0xF0) << 4);
        int vBlank() => md[6] + ((md[7] & 0x0F) << 8);
        int hSyncOff() => md[8] + ((md[11] & 0xC0) << 2);
        int hSyncWidth() => md[9] + ((md[11] & 0x30) << 4);
        int vSyncOff() => (md[10] >> 0x04) + ((md[11] & 0x0C) << 2);
        int vSyncWidth() => (md[10] & 0x0F) + ((md[11] & 0x03) << 4);
        int hSizeMd() => md[12] + ((md[14] & 0xF0) << 4);
        int vSizeMd() => md[13] + ((md[14] & 0x0F) << 8);
        int hBorder() => md[15];
        int vBorder() => md[16];
        int interlaced() => (md[17] & 0x80) >> 7;
        int stereo() => (md[17] & 0x60) >> 5;
        int stereo1() => (md[17] & 0x1);
        int sync_t() => (md[17] & 0x18) >> 3;
        int misc() => (md[17] & 0x06) >> 1;
        auto supportedAspects() => md[14]; 
        ubyte preferedAspects() => (md[AspectBlankingOff] & 0xe0) >> 5;
        ubyte supportedBlanking() => (md[AspectBlankingOff] & 0x18) >> 3;
        ubyte supportedScaling() => (md[SupportedScalingOff] & 0xF0) >> 4;
        auto preferredRefresh() => md[PreferredRefreshOff];


        int minVOffset() => (!!(dt[4] & 0x01)) * 255;
        int maxVOffset() => (!!(dt[4] & 0x02)) * 255;
        int minHOffset() => (!!(dt[4] & 0x04)) * 255;
        int maxHOffset() => (!!(dt[4] & 0x08)) * 255;

        int minV() => dt[5] + minVOffset();
        int maxV() => dt[6] + maxVOffset();
        int minH() => dt[7] + minHOffset();
        int maxH() => dt[8] + maxHOffset();
        ubyte maxClock() => dt[9];
        bool have2NdGtf() => dt[10] == 0x02;
        int f2NdGtf() => dt[12] << 1;
        int c2NdGtf() => dt[13] / 2;
        int m2NdGtf() => dt[14] + (dt[15] << 8);
        ubyte k2NdGtf() => dt[16];
        int j2NdGtf() => dt[17] / 2;
        bool haveCvt() => dt[10] == 0x04;
        int maxClockKhz() => (maxClock() * 10_000) - (dt[12] >> 2) * 250;
        auto maxWidth() =>
            (dt[13] == 0) ? 0 : (dt[13] + ((dt[12] & 0x03) << 8)) << 3;

        
    }

    DetBlock[4] detBlocks;

    ubyte extensionCount;
    ubyte checksum;

@nogc nothrow:
    /* extract information from vendor section */
    char[4] name() {
        char[4] l;
        l[0] = ((manufacturer[0] & 0x7C) >> 2) + cast(char)'@';
        l[1] = ((manufacturer[0] & 0x03) << 3) + ((manufacturer[1] & 0xE0) >> 5) + cast(char)'@';
        l[2] = (manufacturer[1] & 0x1F) + cast(char)'@';
        l[3] = '\0';
        return l;
    }

    int prodId() => prodId_[0] + (prodId_[1] << 8);
    uint serial() => serial_[0] + (serial_[1] << 8) + (serial_[2] << 16) + (serial_[3] << 24);
    int week() => week_ & 0xFF;
    int year() => (year_ & 0xFF) + 1990;

    /* extract information from display section */
    ubyte inputType() => (input & 0x80) >> 7;
    ubyte inputVoltage() => (input & 0x60) >> 5;
    ubyte setup() => (input & 0x10) >> 4;
    ubyte sync() => input & 0x0F;
    bool dfp() => input & 0x01;
    ubyte bpc() => (input & 0x70) >> 4;
    ubyte digitalInterface() => input & 0x0F;
    float gamma() => .gamma(this.gamma_);
    uint dpms() => (feat & 0xE0) >> 5;
    uint displayType() => (feat & 0x18) >> 3;
    uint msc() => feat & 0x7;

    float redX() => chroma(rgLow, redX_, 6).normCIE;
    float redY() => chroma(rgLow, redY_, 4).normCIE;
    float greenX() => chroma(rgLow, greenX_, 2).normCIE;
    float greenY() => chroma(rgLow, greenY_, 0).normCIE;
    float blueX() => chroma(bwLow, blueX_, 6).normCIE;
    float blueY() => chroma(bwLow, blueY_, 4).normCIE;
    float whiteX() => chroma(bwLow, whiteX_, 2).normCIE;
    float whiteY() => chroma(bwLow, whiteY_, 0).normCIE;
}

union EdidParser {
    ubyte[128] data;

    EdidRec edid;
}

/* detailed timing info of non standard timings */
enum DET_TIMING_SECTION = (54);
enum DET_TIMING_INFO_LEN = 18;
enum MONITOR_DESC_LEN = DET_TIMING_INFO_LEN;
enum DET_TIMING_INFO_NUM = DET_TIMINGS;
enum DET_TIMING_LENGTH = (DET_TIMING_INFO_LEN * DET_TIMING_INFO_NUM);

/* number of EDID sections to follow */
enum NO_EDID = (DET_TIMING_SECTION + DET_TIMING_LENGTH);
/* one byte checksum */
enum CHECKSUM = (NO_EDID + 1);

static if ((CHECKSUM != (EDID1_LEN - 1))) {
static assert(0, "EDID1 length != 128!");
}

enum string SECTION(string x,string y) = `cast(ubyte*)(` ~ x ~ ` + ` ~ y ~ `)`;
enum string GET_ARRAY(string y) = `(cast(ubyte*)(c + ` ~ y ~ `))`;
enum string GET(string y) = `*cast(ubyte*)(c + ` ~ y ~ `)`;

//needs for get_whitepoint_section
auto gamma(float val) => val == 0xFF ? 0.0 : (val + 100.0) / 100.0;

/* color characteristics */
auto chroma(uint low, uint high, uint off) => (high << 2) | ((low & (0x03 << off)) >> off);
auto normCIE(float x) => x / 1024.0; 

/* extract information from established timing section */
bool validTiming(ubyte* c) => !(((c[0] == 0x01) && (c[1] == 0x01)) 
                        || ((c[0] == 0x00) && (c[1] == 0x00)) 
                        || ((c[0] == 0x20) && (c[1] == 0x20)));

ushort hSize1(ubyte* c) => (c[0] + 31) << 3;
ubyte ratio(ubyte* c) => (c[1] & 0xC0) >> 6;

enum Ratios{
    _1_1 = 0,
/* EDID Ver. 1.3 redefined this */
    _16_10 = _1_1,
    _4_3 = 1,
    _5_4 = 2,
    _16_9 = 3
}

int vSize1(ubyte* c, edid_version* v) {
    with(Ratios) final switch(c.ratio) { 
        case _1_1: return (v.version_ > 1 || v.revision > 2) 
                    ? (c.hSize1 * 10 / 16) : c.hSize1;
        case _4_3: return c.hSize1 * 3 / 4;
        case _5_4: return c.hSize1 * 4 / 5;
        case _16_9: return c.hSize1 * 9 / 16;
    }
}
ubyte refreshR(ubyte* c) => (c[1] & 0x3F) + 60;
ubyte idLow(ubyte* c) => c[0];
ushort idHigh(ubyte* c) => c[1] << 8;
ushort stdTimingId(ubyte* c) => idLow(c) | idHigh(c);

enum SupportedAspects {
    _4_3 =   0x80,
    _16_9 =  0x40,
    _16_10 = 0x20,
    _5_4 =   0x10,
    _15_9 =  0x08
}

enum AspectBlankingOff = 15;
enum PreferedAspects {
    _4_3 =   0,
    _16_9 =  1,
    _16_10 = 2,
    _5_4 =   3,
    _15_9 =  4
}


enum CvtType {
    Standard = 1 << 0,
    Reduced = 1 << 1
}

enum SupportedScalingOff = 16;
enum ScalingHVMask {
    VStretch = 1 << 0,
    VShrink = 1 << 1,
    HStretch = 1 << 2,
    HShrink = 1 << 3
}

enum PreferredRefreshOff = 17;

auto whiteX_Add(ubyte* c, uint off) => chroma(c[off], c[off + 1], 2).normCIE;
auto whiteY_Add(ubyte* c, uint off) => chroma(c[off], c[off + 2], 0).normCIE;

struct cea_speaker_block {
    ubyte FLR;/*:1 !!*/
    ubyte LFE;/*:1 !!*/
    ubyte FC;/*:1 !!*/
    ubyte RLR;/*:1 !!*/
    ubyte RC;/*:1 !!*/
    ubyte FLRC;/*:1 !!*/
    ubyte RLRC;/*:1 !!*/
    ubyte FLRW;/*:1 !!*/
    ubyte FLRH;/*:1 !!*/
    ubyte TC;/*:1 !!*/
    ubyte FCH;/*:1 !!*/
    ubyte Resv;/*:5 !!*/
    ubyte ResvByte;
}

struct cea_vendor_block_hdmi {
    ubyte portB;/*:4 !!*/
    ubyte portA;/*:4 !!*/
    ubyte portD;/*:4 !!*/
    ubyte portC;/*:4 !!*/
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
    };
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
    ubyte len;/*:5 !!*/
    ubyte tag;/*:3 !!*/
    union _U {
        cea_video_block video;
        cea_audio_block audio;
        cea_vendor_block vendor;
        cea_speaker_block speaker;
    }_U u;
}

 /* _XFREE86_EDID_PRIV_H_ */
