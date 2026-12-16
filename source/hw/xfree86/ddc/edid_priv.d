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
public import hw.xfree86.ddc.cea;
import interpret_edid;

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

    struct StdTiming {
        ubyte[2] bytes;

    @nogc nothrow:
        ushort hSize1() => (bytes[0] + 31) << 3;
        ubyte ratio() => (bytes[1] & 0xC0) >> 6;

        int vSize1(edid_version* v) {
            with(Ratios) final switch(this.ratio) { 
                case _1_1: return (v.version_ > 1 || v.revision > 2) 
                            ? (this.hSize1 * 10 / 16) : this.hSize1;
                case _4_3: return this.hSize1 * 3 / 4;
                case _5_4: return this.hSize1 * 4 / 5;
                case _16_9: return this.hSize1 * 9 / 16;
            }
        }

        ubyte refreshR() => (bytes[1] & 0x3F) + 60;
        ubyte idLow() => bytes[0];
        ushort idHigh() => bytes[1] << 8;
        ushort stdTimingId() => idLow() | idHigh();
        bool isValid() => !(((bytes[0] == 0x01) && (bytes[1] == 0x01)) 
                        || ((bytes[0] == 0x00) && (bytes[1] == 0x00)) 
                        || ((bytes[0] == 0x20) && (bytes[1] == 0x20)));

        void fillStdTimings(std_timings* t, edid_version* v) {
            t.hsize = this.hSize1;
            t.vsize = this.vSize1(v);
            t.refresh = this.refreshR;
            t.id = this.stdTimingId;
        }
    }

    StdTiming[8] stdTimings; 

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
        ubyte preferedAspects() => (md[15] & 0xe0) >> 5;
        ubyte supportedBlanking() => (md[15] & 0x18) >> 3;
        ubyte supportedScaling() => (md[16] & 0xF0) >> 4;
        auto preferredRefresh() => md[17];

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

        void getMonitorRanges(monitor_ranges* r) {
            r.min_v = this.minV;
            r.max_v = this.maxV;
            r.min_h = this.minH;
            r.max_h = this.maxH;
            r.max_clock = 0;
            if (this.maxClock != 0xff)      /* is specified? */
                r.max_clock = this.maxClock * 10 + 5;

            r.display_range_timing_flags = cast(DR_timing_flags)this.dt[10];

            if (this.have2NdGtf) {
                r.gtf_2nd_f = this.f2NdGtf;
                r.gtf_2nd_c = this.c2NdGtf;
                r.gtf_2nd_m = this.m2NdGtf;
                r.gtf_2nd_k = this.k2NdGtf;
                r.gtf_2nd_j = this.j2NdGtf;
            }
            else {
                r.gtf_2nd_f = 0;
            }
            if (this.haveCvt) {
                r.max_clock_khz = this.maxClockKhz;
                r.max_clock = r.max_clock_khz / 1000;
                r.maxwidth = this.maxWidth;
                r.supported_aspect = this.supportedAspects;
                r.preferred_aspect = this.preferedAspects;
                r.supported_blanking = this.supportedBlanking;
                r.supported_scaling = this.supportedScaling;
                r.preferred_refresh = this.preferredRefresh;
            }
            else {
                r.max_clock_khz = 0;
            }        
        }

        void getWhitePoints(whitePoints* wp) {
            wp[0].index = md[5];
            wp[1].index = md[10];
            wp[0].white_x = md.ptr.whiteX_Add(6);
            wp[0].white_y = md.ptr.whiteY_Add(6);
            wp[1].white_x = md.ptr.whiteX_Add(12);
            wp[1].white_y = md.ptr.whiteY_Add(12);
            wp[0].white_gamma = md[9].gamma;
            wp[1].white_gamma = md[14].gamma;
        }

        void getDetailedTimings(detailed_timings* r) {
            r.clock = this.pixelClock;
            r.h_active = this.hActive;
            r.h_blanking = this.hBlank;
            r.v_active = this.vActive;
            r.v_blanking = this.vBlank;
            r.h_sync_off = this.hSyncOff;
            r.h_sync_width = this.hSyncWidth;
            r.v_sync_off = this.vSyncOff;
            r.v_sync_width = this.vSyncWidth;
            r.h_size = this.hSizeMd;
            r.v_size = this.vSizeMd;
            r.h_border = this.hBorder;
            r.v_border = this.vBorder;
            r.interlaced = this.interlaced;
            r.stereo = this.stereo;
            r.stereo_1 = this.stereo1;
            r.sync = this.sync_t;
            r.misc = this.misc;
        }

        void fetchDetailedBlock(detailed_monitor_section* det_mon, edid_version* ver) {
            const(ubyte)[18] empty_block;
            if (ver.version_ == 1 && ver.revision >= 1 && this.isMonitorDesc) {
                MonitorDescType dt = this.getMonitorDescType;
                if( dt == MonitorDescType.AddDummy || dt >= MonitorDescType.AddEstTimings) {
                    det_mon.type = dt;

                    with(MonitorDescType) switch(dt) {
                    case SerialNumber:
                        copy_string(this.md.ptr, det_mon.section.serial.ptr);
                        break;
                    case AsciiStr:
                        copy_string(this.md.ptr, det_mon.section.ascii_data.ptr);
                        break;
                    case MonitorRanges:
                        this.getMonitorRanges(&det_mon.section.ranges);
                        break;
                    case MonitorName:
                        copy_string(this.md.ptr, det_mon.section.name.ptr);
                        break;
                    case AddColorPoint:
                        this.getWhitePoints(det_mon.section.wp.ptr);
                        break;
                    case AddStdTimings:
                        get_dst_timing_section(this.md.ptr, det_mon.section.std_t.ptr, ver);
                        break;
                    case Cvt3ByteData:
                        get_cvt_timing_section(this.md.ptr, det_mon.section.cvt.ptr);
                        break;
                    case AddEstTimings:
                        // memcpy(det_mon.section.est_iii.ptr, this.md.ptr + 6, 6);
                        det_mon.section.est_iii[] = md[6..12];
                        break;
                    case AddDummy, ColorManagementData:
                        break;
                    default: break;
                    }
                }
                else {
                    det_mon.type = MonitorDescType.Unknown;
                }
                if (this.md[3] <= 0x0F && this.md[] != empty_block[]) {
                    det_mon.type = cast(MonitorDescType)(MonitorDescType.Vendor + this.md[3]);
                }
            }
            else {
                det_mon.type = MonitorDescType.DetailedTimings;
                this.getDetailedTimings(&det_mon.section.d_timings);
            }
        }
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

@nogc nothrow:
    void parseVendor(ref vendor r) {
        r.name = edid.name;
        r.prod_id = edid.prodId;
        r.serial = edid.serial;
        r.week = edid.week;
        r.year = edid.year;
    }

    void parseVersion(ref edid_version v) {
        v.version_ = edid.version_;
        v.revision = edid.revision;
    }

    void parseDisplay(ref disp_features f, ref edid_version v) {
        f.input_type = edid.inputType;
        if (!f.input_type) {
            f.input_voltage = edid.inputVoltage;
            f.input_setup = edid.setup;
            f.input_sync = edid.sync;
        }
        else if (v.revision == 2 || v.revision == 3) {
            f.input_dfp = edid.dfp;

        }
        else if (v.revision >= 4) {
            f.input_bpc = edid.bpc;
            f.input_interface = edid.digitalInterface;

        }
        f.hsize = edid.hSize;
        f.vsize = edid.vSize;
        f.gamma = edid.gamma;
        f.dpms = edid.dpms;
        f.display_type = edid.displayType;
        f.msc = edid.msc;
        f.redx = edid.redX;
        f.redy = edid.redY;
        f.greenx = edid.greenX;
        f.greeny = edid.greenY;
        f.bluex = edid.blueX;
        f.bluey = edid.blueY;
        f.whitex = edid.whiteX;
        f.whitey = edid.whiteY;
    }

    void parseEstablishedTimings(ref established_timings r) {
        r.t1 = edid.t1;
        r.t2 = edid.t2;
        r.t_manu = edid.tManu;
    }

    void parseStdTimings(std_timings* r, edid_version* v) {
        foreach (i, ref timingInfo; edid.stdTimings) {
            if (timingInfo.isValid) {
                r[i].hsize = timingInfo.hSize1;
                r[i].vsize = timingInfo.vSize1(v);
                r[i].refresh = timingInfo.refreshR;
                r[i].id = timingInfo.stdTimingId;
            }
            else {
                r[i].hsize = r[i].vsize = r[i].refresh = r[i].id = 0;
            }
        }
    }

    void parseDetailedSection(detailed_monitor_section* det_mon, edid_version* ver) {
        foreach(i, detBlock; edid.detBlocks) {
            detBlock.fetchDetailedBlock(det_mon + i, ver);
        }
    }
}

//needs for get_whitepoint_section
auto gamma(float val) => val == 0xFF ? 0.0 : (val + 100.0) / 100.0;

/* color characteristics */
auto chroma(uint low, uint high, uint off) => (high << 2) | ((low & (0x03 << off)) >> off);
auto normCIE(float x) => x / 1024.0; 

enum Ratios {
    _1_1 = 0,
/* EDID Ver. 1.3 redefined this */
    _16_10 = _1_1,
    _4_3 = 1,
    _5_4 = 2,
    _16_9 = 3
}

enum SupportedAspects {
    _4_3 =   0x80,
    _16_9 =  0x40,
    _16_10 = 0x20,
    _5_4 =   0x10,
    _15_9 =  0x08
}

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

enum ScalingHVMask {
    VStretch = 1 << 0,
    VShrink = 1 << 1,
    HStretch = 1 << 2,
    HShrink = 1 << 3
}

auto whiteX_Add(ubyte* c, uint off) => chroma(c[off], c[off + 1], 2).normCIE;
auto whiteY_Add(ubyte* c, uint off) => chroma(c[off], c[off + 2], 0).normCIE;