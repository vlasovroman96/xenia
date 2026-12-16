module interpret_edid;
@nogc nothrow:
extern(C): __gshared:
/*
 * Copyright 1998 by Egbert Eich <Egbert.Eich@Physik.TU-Darmstadt.DE>
 * Copyright 2007 Red Hat, Inc.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice (including the next
 * paragraph) shall be included in all copies or substantial portions of the
 * Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL
 * THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 * DEALINGS IN THE SOFTWARE.
 *
 * interpret_edid.c: interpret a primary EDID block
 */
import build.xorg_config;

// //import stdbool;
import core.stdc.stdint;
import core.stdc.string;

import edid_priv;

import hw.xfree86.os_support.xf86_OSproc;;
import xf86DDC_priv;
import os.log;
import hw.xfree86.common.edid;
import hw.xfree86.common.xf86Helper;
import common.math;
import os.string;
import core.stdc.stdint;
import core.sys.posix.unistd;
import   core.stdc.stdio;
import core.stdc.stdlib;
import dix.globals;
import os.os;
import edid_priv;

enum EXT_TAG =   0x00;
enum EXT_REV =   0x01;
enum CEA_EXT =   0x02;
enum VTB_EXT =   0x10;
enum DI_EXT =    0x40;
enum LS_EXT =    0x50;
enum MI_EXT =    0x60;

enum CEA_EXT_MIN_DATA_OFFSET = 4;
enum CEA_EXT_MAX_DATA_OFFSET = 127;
enum CEA_EXT_DET_TIMING_NUM = 6;

enum IEEE_ID_HDMI =    0x000C03;
enum CEA_VIDEO_BLK =   2;
enum CEA_VENDOR_BLK =  3;

struct cea_ext_body {
    ubyte tag;
    ubyte rev;
    ubyte dt_offset;
    ubyte flags;
    cea_data_block data_collection;
}















void find_ranges_section(detailed_monitor_section* det, void* ranges)
{
    if (det.type == MonitorDescType.MonitorRanges && det.section.ranges.max_clock)
        *cast(monitor_ranges**) ranges = &det.section.ranges;
}

void find_max_detailed_clock(detailed_monitor_section* det, void* ret)
{
    if (det.type == MonitorDescType.DetailedTimings) {
        *cast(int*) ret = max(*(cast(int*) ret), det.section.d_timings.clock);
    }
}

void handle_edid_quirks(xf86MonPtr m)
{
    monitor_ranges* ranges = null;

    /*
     * max_clock is only encoded in EDID in tens of MHz, so occasionally we
     * find a monitor claiming a max of 160 with a mode requiring 162, or
     * similar.  Strictly we should refuse to round up too far, but let's
     * see how well this works.
     */

    /* Try to find Monitor Range and max clock, then re-set range value */
    xf86ForEachDetailedBlock(m, &find_ranges_section, &ranges);
    if (ranges && ranges.max_clock) {
        int clock = 0;

        xf86ForEachDetailedBlock(m, &find_max_detailed_clock, &clock);
        if (clock && (ranges.max_clock * 1e6 < clock)) {
            LogMessageVerb(X_WARNING, 1, "EDID timing clock %.2f exceeds claimed max "
                           ~ "%dMHz, fixing\n", clock / 1.0e6, ranges.max_clock);
            ranges.max_clock = cast(int)((clock + 999999) / 1e6);
        }
    }
}

struct det_hv_parameter {
    int real_hsize;
    int real_vsize;
    float target_aspect = 0;
}

void handle_detailed_hvsize(detailed_monitor_section* det_mon, void* data)
{
    det_hv_parameter* p = cast(det_hv_parameter*) data;
    float timing_aspect = void;

    if (det_mon.type == MonitorDescType.DetailedTimings) {
        detailed_timings* timing = void;

        timing = &det_mon.section.d_timings;

        if (!timing.v_size)
            return;

        timing_aspect = cast(float) timing.h_size / timing.v_size;
        if (fabs(1 - (timing_aspect / p.target_aspect)) < 0.05) {
            p.real_hsize = max(p.real_hsize, timing.h_size);
            p.real_vsize = max(p.real_vsize, timing.v_size);
        }
    }
}

void encode_aspect_ratio(xf86MonPtr m)
{
    /*
     * some monitors encode the aspect ratio instead of the physical size.
     * try to find the largest detailed timing that matches that aspect
     * ratio and use that to fill in the feature section.
     */
    if ((m.features.hsize == 16 && m.features.vsize == 9) ||
        (m.features.hsize == 16 && m.features.vsize == 10) ||
        (m.features.hsize == 4 && m.features.vsize == 3) ||
        (m.features.hsize == 5 && m.features.vsize == 4)) {

        det_hv_parameter p = void;

        p.real_hsize = 0;
        p.real_vsize = 0;
        p.target_aspect = cast(float) m.features.hsize / m.features.vsize;

        xf86ForEachDetailedBlock(m, &handle_detailed_hvsize, &p);

        if (!p.real_hsize || !p.real_vsize) {
            m.features.hsize = m.features.vsize = 0;
        }
        else if ((m.features.hsize * 10 == p.real_hsize) &&
                 (m.features.vsize * 10 == p.real_vsize)) {
            /* exact match is just unlikely, should do a better check though */
            m.features.hsize = m.features.vsize = 0;
        }
        else {
            /* convert mm to cm */
            m.features.hsize = (p.real_hsize + 5) / 10;
            m.features.vsize = (p.real_vsize + 5) / 10;
        }

        LogMessageVerb(X_INFO, 1, "Quirked EDID physical size to %dx%d cm\n",
                       m.features.hsize, m.features.vsize);
    }
}

xf86MonPtr parseEDID(int scrnIndex, ubyte* block, size_t size, bool copy)
{
    xf86MonPtr m = cast(xf86MonPtr) calloc(1, ((xf86Monitor).sizeof + (copy ? size : 0)));
    if (!m)
        return null;

    /* make a copy of the EDID block for later reference */
    if (copy) {
        memcpy(&(m[1]), block, size);
        block = cast(ubyte*)&m[1];
    }

    m.scrnIndex = scrnIndex;
    m.rawData = block;

    EdidParser parser = {block[0..size]};
    parser.parseVendor(m.vendor_);
    parser.parseVersion(m.ver);
    if (!validate_version(scrnIndex, &(m.ver)))
        goto error;
    parser.parseDisplay(m.features, m.ver);
    parser.parseEstablishedTimings(m.timings1);
    parser.parseStdTimings(m.timings2.ptr, &m.ver);
    parser.parseDetailedSection(m.det_mon.ptr, &m.ver);
    m.no_sections = block[127];

    handle_edid_quirks(m);
    encode_aspect_ratio(m);

    if (size > 128)
        m.flags |= EDID_COMPLETE_RAWDATA;

    /* possibly add more extended parsing here, eg. HDR information */

    return m;

 error:
    free(m);
    return null;
}

/* new entry point, should be used whenever possible */
xf86MonPtr xf86ParseEDID(ScrnInfoPtr pScrn, ubyte* block, size_t size)
{
    if (!pScrn || !block || !size)
        return null;

    return parseEDID(pScrn.scrnIndex, block, size, true);
}

/* old entry point, deprecated but still needed for backwards compat */
xf86MonPtr xf86InterpretEDID(int scrnIndex, ubyte* block)
{
    if (!block)
        return null;

    return parseEDID(scrnIndex, block, EdidRec.sizeof, false);
}

int get_cea_detail_timing(ubyte* blk, xf86MonPtr mon, detailed_monitor_section* det_mon)
{
    int dt_num = void;
    int dt_offset = (cast(cea_ext_body*) blk).dt_offset;

    dt_num = 0;

    if (dt_offset < CEA_EXT_MIN_DATA_OFFSET)
        return dt_num;

    for (; dt_offset < (CEA_EXT_MAX_DATA_OFFSET - EdidRec.DetBlock.sizeof) &&
        dt_num < CEA_EXT_DET_TIMING_NUM; dt_offset += EdidRec.DetBlock.sizeof) {
        auto block = cast(EdidRec.DetBlock*)(blk + dt_offset);
        block.fetchDetailedBlock(det_mon + dt_num, &mon.ver);
        dt_num = dt_num + 1;
    }

    return dt_num;
}

void handle_cea_detail_block(ubyte* ext, xf86MonPtr mon, handle_detailed_fn fn, void* data)
{
    int i = void;
    detailed_monitor_section[CEA_EXT_DET_TIMING_NUM] det_mon = void;
    int det_mon_num = void;

    det_mon_num = get_cea_detail_timing(ext, mon, det_mon.ptr);

    for (i = 0; i < det_mon_num; i++)
        fn(det_mon.ptr + i, data);
}

void xf86ForEachDetailedBlock(xf86MonPtr mon, handle_detailed_fn fn, void* data)
{
    int i = void;
    ubyte* ext = void;

    if (mon is null)
        return;

    for (i = 0; i < DET_TIMINGS; i++)
        fn(mon.det_mon.ptr + i, data);

    for (i = 0; i < mon.no_sections; i++) {
        ext = mon.rawData + EdidRec.sizeof * (i + 1);
        switch (ext[EXT_TAG]) {
        case CEA_EXT:
            handle_cea_detail_block(ext, mon, fn, data);
            break;
        case VTB_EXT:
        case DI_EXT:
        case LS_EXT:
        case MI_EXT:
            break;
        default: break;}
    }
}

cea_data_block* extract_cea_data_block(ubyte* ext, int data_type)
{
    cea_ext_body* cea = void;
    cea_data_block* data_collection = void;
    cea_data_block* data_end = void;

    cea = cast(cea_ext_body*) ext;

    if (cea.dt_offset <= CEA_EXT_MIN_DATA_OFFSET)
        return null;

    data_collection = &cea.data_collection;
    data_end = cast(cea_data_block*) (cea.dt_offset + ext);

    for (; data_collection < data_end;) {

        if (data_type == data_collection.tag) {
            return data_collection;
        }
        data_collection = cast(cea_data_block*) (cast(void*) (cast(ubyte*) data_collection +
                                    data_collection.len + 1));
    }

    return null;
}

void handle_cea_video_block(ubyte* ext, handle_video_fn fn, void* data)
{
    cea_video_block* video = void;
    cea_video_block* video_end = void;
    cea_data_block* data_collection = void;

    data_collection = extract_cea_data_block(ext, CEA_VIDEO_BLK);
    if (data_collection is null)
        return;

    video = &data_collection.u.video;
    video_end = cast(cea_video_block*)
        (cast(ubyte*) video + data_collection.len);

    for (; video < video_end; video = video + 1) {
        fn(video, data);
    }
}

void xf86ForEachVideoBlock(xf86MonPtr mon, handle_video_fn fn, void* data)
{
    int i = void;
    ubyte* ext = void;

    if (mon is null)
        return;

    for (i = 0; i < mon.no_sections; i++) {
        ext = mon.rawData + EdidRec.sizeof * (i + 1);
        switch (ext[EXT_TAG]) {
        case CEA_EXT:
            handle_cea_video_block(ext, fn, data);
            break;
        case VTB_EXT:
        case DI_EXT:
        case LS_EXT:
        case MI_EXT:
            break;
        default: break;}
    }
}

Bool cea_db_offsets(ubyte* cea, int* start, int* end)
{
    /* Data block offset in CEA extension block */
    *start = CEA_EXT_MIN_DATA_OFFSET;
    *end = cea[2];
    if (*end == 0)
        *end = CEA_EXT_MAX_DATA_OFFSET;
    if (*end < CEA_EXT_MIN_DATA_OFFSET || *end > CEA_EXT_MAX_DATA_OFFSET)
        return False;
    return True;
}

int cea_db_len(ubyte* db)
{
    return db[0] & 0x1f;
}

int cea_db_tag(ubyte* db)
{
    return db[0] >> 5;
}

alias handle_cea_db_fn = void function(ubyte*, void*);

void cea_for_each_db(xf86MonPtr mon, handle_cea_db_fn fn, void* data)
{
    int i = void;

    if (!mon)
        return;

    if (!(mon.flags & EDID_COMPLETE_RAWDATA))
        return;

    if (!mon.no_sections)
        return;

    if (!mon.rawData)
        return;

    for (i = 0; i < mon.no_sections; i++) {
        int start = void, end = void, offset = void;
        ubyte* ext = void;

        ext = mon.rawData + EdidRec.sizeof * (i + 1);
        if (ext[EXT_TAG] != CEA_EXT)
            continue;

        if (!cea_db_offsets(ext, &start, &end))
            continue;

        for (offset = start;
             offset < end && offset + cea_db_len(&ext[offset]) < end;
             offset += cea_db_len(&ext[offset]) + 1)
                fn(&ext[offset], data);
    }
}

struct find_hdmi_block_data {
    cea_data_block* hdmi;
}

void find_hdmi_block(ubyte* db, void* data)
{
    find_hdmi_block_data* result = cast(find_hdmi_block_data*)data;
    int oui = void;

    if (cea_db_tag(db) != CEA_VENDOR_BLK)
        return;

    if (cea_db_len(db) < 5)
        return;

    oui = (db[3] << 16) | (db[2] << 8) | db[1];
    if (oui == IEEE_ID_HDMI)
        result.hdmi = cast(cea_data_block*)db;
}

cea_data_block* xf86MonitorFindHDMIBlock(xf86MonPtr mon)
{
    find_hdmi_block_data result = { null };

    cea_for_each_db(mon, &find_hdmi_block, &result);

    return result.hdmi;
}

xf86MonPtr xf86InterpretEEDID(int scrnIndex, ubyte* block)
{
    return xf86InterpretEDID(scrnIndex, block);
}

void get_cvt_timing_section(ubyte* c, cvt_timings* r)
{
    int i = void;

    for (i = 0; i < 4; i++) {
        if (c[0] && c[1] && c[2]) {
            r[i].height = (c[0] + ((c[1] & 0xF0) << 8) + 1) * 2;
            switch (c[1] & 0xc0) {
            case 0x00:
                r[i].width = r[i].height * 4 / 3;
                break;
            case 0x40:
                r[i].width = r[i].height * 16 / 9;
                break;
            case 0x80:
                r[i].width = r[i].height * 16 / 10;
                break;
            case 0xc0:
                r[i].width = r[i].height * 15 / 9;
                break;
            default: break;}
            switch (c[2] & 0x60) {
            case 0x00:
                r[i].rate = 50;
                break;
            case 0x20:
                r[i].rate = 60;
                break;
            case 0x40:
                r[i].rate = 75;
                break;
            case 0x60:
                r[i].rate = 85;
                break;
            default: break;}
            r[i].rates = c[2] & 0x1f;
        }
        else {
            return;
        }
        c += 3;
    }
}

void copy_string(ubyte* c, ubyte* s)
{
    int i = void;

    c = c + 5;
    for (i = 0; (i < 13 && *c != 0x0A); i++)
        *(s++) = *(c++);
    *s = 0;
    while (i-- && (*--s == 0x20))
        *s = 0;
}

void get_dst_timing_section(ubyte* c, std_timings* t, edid_version* v)
{
    c = c + 5;
    auto timings = *cast(EdidRec.StdTiming[5]*)c;
    foreach(j, timing; timings) {
        timing.fillStdTimings(&t[j], v);
    }
}

enum MAX_EDID_MINOR = 4;

Bool validate_version(int scrnIndex, edid_version* r)
{
    if (r.version_ != 1) {
        xf86DrvMsg(scrnIndex, X_ERROR, "Unknown EDID version %d\n", r.version_);
        return False;
    }

    if (r.revision > MAX_EDID_MINOR)
        xf86DrvMsg(scrnIndex, X_WARNING,
                   "Assuming version 1.%d is compatible with 1.%d\n",
                   r.revision, MAX_EDID_MINOR);

    return True;
}

Bool gtf_supported(xf86MonPtr mon)
{
    int i = void;

    if (!mon)
        return False;

    if ((mon.ver.version_ == 1) && (mon.ver.revision < 4)) 
        return gtfSupported(mon.features.msc);
    else {
        for (i = 0; i < DET_TIMINGS; i++) {
            detailed_monitor_section* det_timing_des = &(mon.det_mon[i]);
            if (det_timing_des && (det_timing_des.type == MonitorDescType.MonitorRanges) && (mon.features.msc & 0x1) &&
                (det_timing_des.section.ranges.display_range_timing_flags == DR_DEFAULT_GTF
                || det_timing_des.section.ranges.display_range_timing_flags == DR_SECONDARY_GTF))
                    return True;
        }
    }

    return False;
}

bool xf86Monitor_gtf_supported(xf86MonPtr monitor)
{
    if (!monitor)
        return false;

    return gtfSupported(monitor.features.msc);
}
