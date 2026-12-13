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
    ubyte[110] data;

    alias data this;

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
}

union EdidParser {
    ubyte[128] data;

    EdidRec edid;
}
/* vendor section */
enum VENDOR_SECTION = 8;
enum V_MANUFACTURER = 0;
enum V_PROD_ID = (V_MANUFACTURER + 2);
enum V_SERIAL = (V_PROD_ID + 2);
enum V_WEEK = (V_SERIAL + 4);
enum V_YEAR = (V_WEEK + 1);
enum VENDOR_LENGTH = (V_YEAR + 1);

/* EDID version */
enum VERSION_SECTION = (VENDOR_SECTION + VENDOR_LENGTH);
enum V_VERSION = 0;
enum V_REVISION = (V_VERSION + 1);
enum VERSION_LENGTH = (V_REVISION + 1);

/* display information */
enum DISPLAY_SECTION = (VERSION_SECTION + VERSION_LENGTH);
enum D_INPUT = 0;
enum D_HSIZE = (D_INPUT + 1);
enum D_VSIZE = (D_HSIZE + 1);
enum D_GAMMA = (D_VSIZE + 1);
enum FEAT_S = (D_GAMMA + 1);
enum D_RG_LOW = (FEAT_S + 1);
enum D_BW_LOW = (D_RG_LOW + 1);
enum D_REDX = (D_BW_LOW + 1);
enum D_REDY = (D_REDX + 1);
enum D_GREENX = (D_REDY + 1);
enum D_GREENY = (D_GREENX + 1);
enum D_BLUEX = (D_GREENY + 1);
enum D_BLUEY = (D_BLUEX + 1);
enum D_WHITEX = (D_BLUEY + 1);
enum D_WHITEY = (D_WHITEX + 1);
enum DISPLAY_LENGTH = (D_WHITEY + 1);

/* supported VESA and other standard timings */
enum ESTABLISHED_TIMING_SECTION = (DISPLAY_SECTION + DISPLAY_LENGTH);
enum E_T1 = 0;
enum E_T2 = (E_T1 + 1);
enum E_TMANU = (E_T2 + 1);
enum E_TIMING_LENGTH = (E_TMANU + 1);

/* non predefined standard timings supported by display */
enum STD_TIMING_SECTION = (ESTABLISHED_TIMING_SECTION + E_TIMING_LENGTH);
enum STD_TIMING_INFO_LEN = 2;
enum STD_TIMING_INFO_NUM = STD_TIMINGS;
enum STD_TIMING_LENGTH = (STD_TIMING_INFO_LEN * STD_TIMING_INFO_NUM);

/* detailed timing info of non standard timings */
enum DET_TIMING_SECTION = (STD_TIMING_SECTION + STD_TIMING_LENGTH);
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

/* extract information from display section */
ubyte inputType(ubyte* c) => (c[D_INPUT] & 0x80) >> 7;
ubyte inputVoltage(ubyte* c) => (c[D_INPUT] & 0x60) >> 5;
ubyte setup(ubyte* c) => (c[D_INPUT] & 0x10) >> 4;
ubyte sync(ubyte* c) => c[D_INPUT] & 0x0F;
bool dfp(ubyte* c) => c[D_INPUT] & 0x01;
ubyte bpc(ubyte* c) => (c[D_INPUT] & 0x70) >> 4;
ubyte digitalInterface(ubyte* c) => c[D_INPUT] & 0x0F;
auto gamma(ubyte val) => val == 0xFF ? 0.0 : (val + 100.0) / 100.0;
uint dpms(ubyte* c) => (c[FEAT_S] & 0xE0) >> 5;
uint displayType(ubyte* c) => (c[FEAT_S] & 0x18) >> 3;
uint msc(ubyte* c) => c[FEAT_S] & 0x7;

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

/* EDID Ver. >= 1.2 */
/**
 * Returns true if the pointer is the start of a monitor descriptor block
 * instead of a detailed timing descriptor.
 *
 * Checking the reserved pad fields for zeroes fails on some monitors with
 * broken empty ASCII strings.  Only the first two bytes are reliable.
 */
bool isMonitorDesc(ubyte* c) => (c[0] == 0) && (c[1] == 0);
int pixelClock(ubyte* c) => (c[0] + (c[1] << 8)) * 10_000;
int hActive(ubyte* c) => c[2] + ((c[4] & 0xF0) << 4);
int hBlank(ubyte* c) => c[3] + ((c[4] & 0x0F) << 8);
int vActive(ubyte* c) => c[5] + ((c[7] & 0xF0) << 4);
int vBlank(ubyte* c) => c[6] + ((c[7] & 0x0F) << 8);
int hSyncOff(ubyte* c) => c[8] + ((c[11] & 0xC0) << 2);
int hSyncWidth(ubyte* c) => c[9] + ((c[11] & 0x30) << 4);
int vSyncOff(ubyte* c) => (c[10] >> 0x04) + ((c[11] & 0x0C) << 2);
int vSyncWidth(ubyte* c) => (c[10] & 0x0F) + ((c[11] & 0x03) << 4);
int hSize(ubyte* c) => c[12] + ((c[14] & 0xF0) << 4);
int vSize(ubyte* c) => c[13] + ((c[14] & 0x0F) << 8);
int hBorder(ubyte* c) => c[15];
int vBorder(ubyte* c) => c[16];
int interlaced(ubyte* c) => (c[17] & 0x80) >> 7;
int stereo(ubyte* c) => (c[17] & 0x60) >> 5;
int stereo1(ubyte* c) => (c[17] & 0x1);
int sync_t(ubyte* c) => (c[17] & 0x18) >> 3;
int misc(ubyte* c) => (c[17] & 0x06) >> 1;

MonitorDescType getMonitorDescType(ubyte* c) => cast(MonitorDescType)c[3];

int minVOffset(ubyte* c) => (!!(c[4] & 0x01)) * 255;
int maxVOffset(ubyte* c) => (!!(c[4] & 0x02)) * 255;
int minHOffset(ubyte* c) => (!!(c[4] & 0x04)) * 255;
int maxHOffset(ubyte* c) => (!!(c[4] & 0x08)) * 255;

int minV(ubyte* c) => c[5] + minVOffset(c);
int maxV(ubyte* c) => c[6] + maxVOffset(c);
int minH(ubyte* c) => c[7] + minHOffset(c);
int maxH(ubyte* c) => c[8] + maxHOffset(c);
ubyte maxClock(ubyte* c) => c[9];
bool have2NdGtf(ubyte* c) => c[10] == 0x02;
int f2NdGtf(ubyte* c) => c[12] << 1;
int c2NdGtf(ubyte* c) => c[13] / 2;
int m2NdGtf(ubyte* c) => c[14] + (c[15] << 8);
ubyte k2NdGtf(ubyte* c) => c[16];
int j2NdGtf(ubyte* c) => c[17] / 2;
bool haveCvt(ubyte* c) => c[10] == 0x04;
int maxClockKhz(ubyte* c) => (maxClock(c) * 10_000) - (c[12] >> 2) * 250;
auto maxWidth(ubyte* c) =>
    (c[13] == 0) ? 0 : (c[13] + ((c[12] & 0x03) << 8)) << 3;

auto supportedAspects(ubyte* c) => c[14]; 
enum SupportedAspects {
    _4_3 =   0x80,
    _16_9 =  0x40,
    _16_10 = 0x20,
    _5_4 =   0x10,
    _15_9 =  0x08
}

enum AspectBlankingOff = 15;
ubyte preferedAspects(ubyte* c) => (c[AspectBlankingOff] & 0xe0) >> 5;
enum PreferedAspects {
    _4_3 =   0,
    _16_9 =  1,
    _16_10 = 2,
    _5_4 =   3,
    _15_9 =  4
}

ubyte supportedBlanking(ubyte* c) => (c[AspectBlankingOff] & 0x18) >> 3;

enum CvtType {
    Standard = 1 << 0,
    Reduced = 1 << 1
}

enum SupportedScalingOff = 16;
ubyte supportedScaling(ubyte* c) => (c[SupportedScalingOff] & 0xF0) >> 4;
enum ScalingHVMask {
    VStretch = 1 << 0,
    VShrink = 1 << 1,
    HStretch = 1 << 2,
    HShrink = 1 << 3
}

enum PreferredRefreshOff = 17;
auto preferredRefresh(ubyte* c) => c[PreferredRefreshOff];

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
