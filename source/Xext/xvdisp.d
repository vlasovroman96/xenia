module Xext.xvdisp;
@nogc nothrow:
extern(C): __gshared:
import core.stdc.config: c_long, c_ulong;
/***********************************************************
Copyright 1991 by Digital Equipment Corporation, Maynard, Massachusetts,
and the Massachusetts Institute of Technology, Cambridge, Massachusetts.

                        All Rights Reserved

Permission to use, copy, modify, and distribute this software and its
documentation for any purpose and without fee is hereby granted,
provided that the above copyright notice appear in all copies and that
both that copyright notice and this permission notice appear in
supporting documentation, and that the names of Digital or MIT not be
used in advertising or publicity pertaining to distribution of the
software without specific, written prior permission.

DIGITAL DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE, INCLUDING
ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS, IN NO EVENT SHALL
DIGITAL BE LIABLE FOR ANY SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR
ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS
SOFTWARE.
******************************************************************/

import build.xlibre_server;

import core.stdc.string;

//import x11.X;
//import x11.Xproto;
// //import externs.X11.extensions.Xv;
// //import externs.X11.extensions.Xvproto;
import externs.X11.extensions.shmproto;

import dix.dix_priv;
import dix.rpcbuf;
import dix.request_priv;
import dix.screenint_priv;
import Xext.shm;
import hw.xfree86.common.xvmcext;
import Xext.panoramiX;
import Xext.panoramiXsrv;
import Xext.shm_priv;
import Xext.xvdix_priv;
import dix.scrnintstr;
import dix.window;
import dix.pixmap;
import dix.dixstruct_priv;
import dix.resource;

import Xext.xvdisp;
import externs.X11.extensions.Xvproto;
import externs.X11.extensions.Xv;
import dix.dixutils;
import dix.gc;
import os.log;
import Xext.xvmain;
import dix.screen_hooks;
import dix.atom;
import dix.dispatch;
import common.bytes;
import common.swap;


static if(XINERAMA){
c_ulong XvXRTPort;
} /* XINERAMA */

private int ProcXvQueryExtension(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvQueryExtensionReq);

    xvQueryExtensionReply reply = {
        version_: XvVersion,
        revision: XvRevision
    };

    // reply.`version` = XvVersion;

    XReplyFieldCard16(client, &reply.version_);
    XReplyFieldCard16(client, &reply.revision);

    return mixin(X_SEND_REPLY_SIMPLE!("client", "reply"));
}

private int ProcXvQueryAdaptors(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvQueryAdaptorsReq);
    XRequestFieldCard32(client, &stuff.window);

    int na = void, nf = void, rc = void;
    XvAdaptorPtr pa = void;
    XvFormatPtr pf = void;
    WindowPtr pWin = void;
    ScreenPtr pScreen = void;
    XvScreenPtr pxvs = void;

    rc = dixLookupWindow(&pWin, stuff.window, client, DixGetAttrAccess);
    if (rc != Success)
        return rc;

    pScreen = pWin.drawable.pScreen;
    pxvs = cast(XvScreenPtr) dixLookupPrivate(&pScreen.devPrivates,
                                          XvGetScreenKey());

    size_t numAdaptors = 0;
    RPCBuffer rpcbuf = { swapped: cast(bool)client.swapped, err_clear: True };

    if (pxvs) {
        numAdaptors = pxvs.nAdaptors;
        na = pxvs.nAdaptors;
        pa = pxvs.pAdaptors;
        while (na--) {
            /* xvAdaptorInfo */
            rpcbuf.writeCard32(cast(uint)pa.base_id);
            rpcbuf.writeCard16( cast(ushort)strlen(pa.name));
            rpcbuf.writeCard16( cast(ushort)pa.nPorts);
            rpcbuf.writeCard16( cast(ushort)pa.nFormats);
            rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pa.type);
            rpcbuf.writeCard8(cast(ubyte)cast(ubyte)0); /* padding */
            rpcbuf.writeStringPad(pa.name.charsToString());

            nf = pa.nFormats;
            pf = pa.pFormats;
            while (nf--) {
                /* xvFormat */
                rpcbuf.writeCard32(cast(uint)pf.visual);
                rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pf.depth);
                rpcbuf.writeCard8(cast(ubyte)cast(ubyte)0); /* padding */
                rpcbuf.writeCard16( cast(ushort)0); /* padding */
                pf++;
            }
            pa++;
        }
    }

    xvQueryAdaptorsReply reply = {
        num_adaptors: cast(ushort)numAdaptors,
    };

    XReplyFieldCard16(client, &reply.num_adaptors);

    return mixin(X_SEND_REPLY_WITH_RPCBUF!("client", "reply", "rpcbuf"));
}

private int ProcXvQueryEncodings(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvQueryEncodingsReq);
    XRequestFieldCard32(client, &stuff.port);

    XvPortPtr pPort = void;
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    RPCBuffer rpcbuf = { swapped: cast(bool)client.swapped, err_clear: True };

    size_t ne = pPort.pAdaptor.nEncodings;
    XvEncodingPtr pe = pPort.pAdaptor.pEncodings;
    while (ne--) {
        size_t nameSize = strlen(pe.name);

        rpcbuf.writeCard32(pe.id);
        rpcbuf.writeCard16( cast(ushort)nameSize);
        rpcbuf.writeCard16( pe.width);
        rpcbuf.writeCard16( pe.height);
        rpcbuf.writeCard16( 0); /* padding */
        rpcbuf.writeCard32(pe.rate.numerator);
        rpcbuf.writeCard32(pe.rate.denominator);
        rpcbuf.writeStringPad( pe.name.charsToString());

        pe++;
    }

    xvQueryEncodingsReply reply = {
        num_encodings: cast(ushort)pPort.pAdaptor.nEncodings,
    };

    XReplyFieldCard16(client, &reply.num_encodings);

    return mixin(X_SEND_REPLY_WITH_RPCBUF!("client", "reply", "rpcbuf"));
}

private int SingleXvPutVideo(ClientPtr client)
{
    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;
    GCPtr pGC = void;
    int status = void;

    mixin(REQUEST!xvPutVideoReq);

    mixin(VALIDATE_DRAWABLE_AND_GC!("stuff.drawable", "pDraw", "DixWriteAccess"));
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    if (!(pPort.pAdaptor.type & XvInputMask) ||
        !(pPort.pAdaptor.type & XvVideoMask)) {
        client.errorValue = cast(uint)stuff.port;
        return BadMatch;
    }

    status = XvdiMatchPort(pPort, pDraw);
    if (status != Success) {
        return status;
    }

    return XvdiPutVideo(client, pDraw, pPort, pGC, stuff.vid_x, stuff.vid_y,
                        stuff.vid_w, stuff.vid_h, stuff.drw_x, stuff.drw_y,
                        stuff.drw_w, stuff.drw_h);
}

static if(XINERAMA){

}

private int ProcXvPutVideo(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvPutVideoReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);
    XRequestFieldCard32(client, &stuff.gc);
    XRequestFieldCard16(client, &stuff.vid_x);
    XRequestFieldCard16(client, &stuff.vid_y);
    XRequestFieldCard16(client, &stuff.vid_w);
    XRequestFieldCard16(client, &stuff.vid_h);
    XRequestFieldCard16(client, &stuff.drw_x);
    XRequestFieldCard16(client, &stuff.drw_y);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);

static if(XINERAMA){
    if (xvUseXinerama)
        return XineramaXvPutVideo(client);
}
    return SingleXvPutVideo(client);
}

private int SingleXvPutStill(ClientPtr client)
{
    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;
    GCPtr pGC = void;
    int status = void;

    mixin(REQUEST!xvPutStillReq);

    mixin(VALIDATE_DRAWABLE_AND_GC!("stuff.drawable", "pDraw", "DixWriteAccess"));
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    if (!(pPort.pAdaptor.type & XvInputMask) ||
        !(pPort.pAdaptor.type & XvStillMask)) {
        client.errorValue = cast(uint)stuff.port;
        return BadMatch;
    }

    status = XvdiMatchPort(pPort, pDraw);
    if (status != Success) {
        return status;
    }

    return XvdiPutStill(client, pDraw, pPort, pGC, stuff.vid_x, stuff.vid_y,
                        stuff.vid_w, stuff.vid_h, stuff.drw_x, stuff.drw_y,
                        stuff.drw_w, stuff.drw_h);
}

static if(XINERAMA){

}

private int ProcXvPutStill(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvPutStillReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);
    XRequestFieldCard32(client, &stuff.gc);
    XRequestFieldCard16(client, &stuff.vid_x);
    XRequestFieldCard16(client, &stuff.vid_y);
    XRequestFieldCard16(client, &stuff.vid_w);
    XRequestFieldCard16(client, &stuff.vid_h);
    XRequestFieldCard16(client, &stuff.drw_x);
    XRequestFieldCard16(client, &stuff.drw_y);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);

static if(XINERAMA){
    if (xvUseXinerama)
        return XineramaXvPutStill(client);
}
    return SingleXvPutStill(client);
}

private int ProcXvGetVideo(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvGetVideoReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);
    XRequestFieldCard32(client, &stuff.gc);
    XRequestFieldCard16(client, &stuff.vid_x);
    XRequestFieldCard16(client, &stuff.vid_y);
    XRequestFieldCard16(client, &stuff.vid_w);
    XRequestFieldCard16(client, &stuff.vid_h);
    XRequestFieldCard16(client, &stuff.drw_x);
    XRequestFieldCard16(client, &stuff.drw_y);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);

    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;
    GCPtr pGC = void;
    int status = void;

    mixin(VALIDATE_DRAWABLE_AND_GC!("stuff.drawable", "pDraw", "DixReadAccess"));
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    if (!(pPort.pAdaptor.type & XvOutputMask) ||
        !(pPort.pAdaptor.type & XvVideoMask)) {
        client.errorValue = cast(uint)stuff.port;
        return BadMatch;
    }

    status = XvdiMatchPort(pPort, pDraw);
    if (status != Success) {
        return status;
    }

    return XvdiGetVideo(client, pDraw, pPort, pGC, stuff.vid_x, stuff.vid_y,
                        stuff.vid_w, stuff.vid_h, stuff.drw_x, stuff.drw_y,
                        stuff.drw_w, stuff.drw_h);
}

private int ProcXvGetStill(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvGetStillReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);
    XRequestFieldCard32(client, &stuff.gc);
    XRequestFieldCard16(client, &stuff.vid_x);
    XRequestFieldCard16(client, &stuff.vid_y);
    XRequestFieldCard16(client, &stuff.vid_w);
    XRequestFieldCard16(client, &stuff.vid_h);
    XRequestFieldCard16(client, &stuff.drw_x);
    XRequestFieldCard16(client, &stuff.drw_y);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);

    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;
    GCPtr pGC = void;
    int status = void;

    mixin(VALIDATE_DRAWABLE_AND_GC!("stuff.drawable", "pDraw", "DixReadAccess"));
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    if (!(pPort.pAdaptor.type & XvOutputMask) ||
        !(pPort.pAdaptor.type & XvStillMask)) {
        client.errorValue = cast(uint)stuff.port;
        return BadMatch;
    }

    status = XvdiMatchPort(pPort, pDraw);
    if (status != Success) {
        return status;
    }

    return XvdiGetStill(client, pDraw, pPort, pGC, stuff.vid_x, stuff.vid_y,
                        stuff.vid_w, stuff.vid_h, stuff.drw_x, stuff.drw_y,
                        stuff.drw_w, stuff.drw_h);
}

private int ProcXvSelectVideoNotify(ClientPtr client)
{
    DrawablePtr pDraw = void;
    int rc = void;

    mixin(X_REQUEST_HEAD_STRUCT!xvSelectVideoNotifyReq);
    XRequestFieldCard32(client, &stuff.drawable);

    rc = dixLookupDrawable(&pDraw, stuff.drawable, client, 0,
                           DixReceiveAccess);
    if (rc != Success)
        return rc;

    return XvdiSelectVideoNotify(client, pDraw, stuff.onoff);
}

private int ProcXvSelectPortNotify(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvSelectPortNotifyReq);
    XRequestFieldCard32(client, &stuff.port);

    XvPortPtr pPort = void;
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    return XvdiSelectPortNotify(client, pPort, stuff.onoff);
}

private int ProcXvGrabPort(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvGrabPortReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.time);

    int result = void, status = void;
    XvPortPtr pPort = void;

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    status = XvdiGrabPort(client, pPort, stuff.time, &result);

    if (status != Success) {
        return status;
    }
    xvGrabPortReply reply = {
        result: cast(ubyte)result
    };

    return mixin(X_SEND_REPLY_SIMPLE!("client", "reply"));
}

private int ProcXvUngrabPort(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvUngrabPortReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.time);

    XvPortPtr pPort = void;
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    return XvdiUngrabPort(client, pPort, stuff.time);
}

private int SingleXvStopVideo(ClientPtr client)
{
    int ret = void;
    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;

    mixin(REQUEST!xvStopVideoReq);

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    ret = dixLookupDrawable(&pDraw, stuff.drawable, client, 0, DixWriteAccess);
    if (ret != Success)
        return ret;

    return XvdiStopVideo(client, pPort, pDraw);
}

static if(XINERAMA){

}

private int ProcXvStopVideo(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvStopVideoReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);

static if(XINERAMA){
    if (xvUseXinerama)
        return XineramaXvStopVideo(client);
}
    return SingleXvStopVideo(client);
}

private int SingleXvSetPortAttribute(ClientPtr client)
{
    int status = void;
    XvPortPtr pPort = void;

    mixin(REQUEST!xvSetPortAttributeReq);

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixSetAttrAccess"));

    if (!atomMgr.validAtom(stuff.attribute)) {
        client.errorValue = cast(uint)stuff.attribute;
        return BadAtom;
    }

    status =
        XvdiSetPortAttribute(client, pPort, stuff.attribute, stuff.value);

    if (status == BadMatch)
        client.errorValue = cast(uint)stuff.attribute;
    else
        client.errorValue = cast(uint)stuff.value;

    return status;
}

static if(XINERAMA){

}

private int ProcXvSetPortAttribute(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvSetPortAttributeReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.attribute);
    XRequestFieldCard32(client, &stuff.value);

static if(XINERAMA){
    if (xvUseXinerama)
        return XineramaXvSetPortAttribute(client);
}
    return SingleXvSetPortAttribute(client);
}

private int ProcXvGetPortAttribute(ClientPtr client)
{
    INT32 value = void;
    int status = void;
    XvPortPtr pPort = void;

    mixin(X_REQUEST_HEAD_STRUCT!xvGetPortAttributeReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.attribute);

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixGetAttrAccess"));

    if (!atomMgr.validAtom(stuff.attribute)) {
        client.errorValue = cast(uint)stuff.attribute;
        return BadAtom;
    }

    status = XvdiGetPortAttribute(client, pPort, stuff.attribute, &value);
    if (status != Success) {
        client.errorValue = cast(uint)stuff.attribute;
        return status;
    }

    xvGetPortAttributeReply reply = {
        value: value
    };

    mixin(X_REPLY_FIELD_CARD32!"value");

    return mixin(X_SEND_REPLY_SIMPLE!("client", "reply"));
}

private int ProcXvQueryBestSize(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvQueryBestSizeReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard16(client, &stuff.vid_w);
    XRequestFieldCard16(client, &stuff.vid_h);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);

    uint actual_width = void, actual_height = void;
    XvPortPtr pPort = void;

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    (*pPort.pAdaptor.ddQueryBestSize) (pPort, stuff.motion,
                                         stuff.vid_w, stuff.vid_h,
                                         stuff.drw_w, stuff.drw_h,
                                         &actual_width, &actual_height);

    xvQueryBestSizeReply reply = {
        actual_width: cast(ushort)actual_width,
        actual_height: cast(ushort)actual_height
    };

    XReplyFieldCard16(client, &reply.actual_width);
    XReplyFieldCard16(client, &reply.actual_height);

    return mixin(X_SEND_REPLY_SIMPLE!("client", "reply"));
}

private int ProcXvQueryPortAttributes(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvQueryPortAttributesReq);
    XRequestFieldCard32(client, &stuff.port);

    int i = void;
    XvPortPtr pPort = void;
    XvAttributePtr pAtt = void;

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixGetAttrAccess"));

    RPCBuffer rpcbuf = { swapped: cast(bool)client.swapped, err_clear: True };

    size_t textSize = 0;
    for (i = 0, pAtt = pPort.pAdaptor.pAttributes;
         i < pPort.pAdaptor.nAttributes; i++, pAtt++) {
        textSize += padForInt32(cast(int)strlen(pAtt.name) + 1);
        rpcbuf.writeCard32(pAtt.flags);
        rpcbuf.writeCard32(pAtt.min_value);
        rpcbuf.writeCard32(pAtt.max_value);
        rpcbuf.writeCard32(padForInt32(cast(uint)strlen(pAtt.name)+1)); /* pass the NULL */
        rpcbuf.writeString0tPad(pAtt.name.charsToString);
    }

    xvQueryPortAttributesReply reply = {
        num_attributes: pPort.pAdaptor.nAttributes,
        text_size: cast(uint)textSize,
    };

    mixin(X_REPLY_FIELD_CARD32!"num_attributes");
    mixin(X_REPLY_FIELD_CARD32!"text_size");

    return mixin(X_SEND_REPLY_WITH_RPCBUF!("client", "reply", "rpcbuf"));
}

private int SingleXvPutImage(ClientPtr client)
{
    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;
    XvImagePtr pImage = null;
    GCPtr pGC = void;
    int status = void, i = void, size = void;
    CARD16 width = void, height = void;

    mixin(REQUEST!xvPutImageReq);

    mixin(VALIDATE_DRAWABLE_AND_GC!("stuff.drawable", "pDraw", "DixWriteAccess"));
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    if (!(pPort.pAdaptor.type & XvImageMask) ||
        !(pPort.pAdaptor.type & XvInputMask)) {
        client.errorValue = cast(uint)stuff.port;
        return BadMatch;
    }

    status = XvdiMatchPort(pPort, pDraw);
    if (status != Success) {
        return status;
    }

    for (i = 0; i < pPort.pAdaptor.nImages; i++) {
        if (pPort.pAdaptor.pImages[i].id == stuff.id) {
            pImage = &(pPort.pAdaptor.pImages[i]);
            break;
        }
    }

    if (!pImage)
        return BadMatch;

    width = stuff.width;
    height = stuff.height;
    size = (*pPort.pAdaptor.ddQueryImageAttributes) (pPort, pImage, &width,
                                                       &height, null, null);
    size += xvPutImageReq.sizeof;
    size = cast(int)int32ForBytes(size);

    if ((width < stuff.width) || (height < stuff.height))
        return BadValue;

    if (client.req_len < size)
        return BadLength;

    return XvdiPutImage(client, pDraw, pPort, pGC, stuff.src_x, stuff.src_y,
                        stuff.src_w, stuff.src_h, stuff.drw_x, stuff.drw_y,
                        stuff.drw_w, stuff.drw_h, pImage,
                        cast(ubyte*) (&stuff[1]), False,
                        stuff.width, stuff.height);
}

static if(XINERAMA){

}

private int ProcXvPutImage(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_AT_LEAST!xvPutImageReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);
    XRequestFieldCard32(client, &stuff.gc);
    XRequestFieldCard32(client, &stuff.id);
    XRequestFieldCard16(client, &stuff.src_x);
    XRequestFieldCard16(client, &stuff.src_y);
    XRequestFieldCard16(client, &stuff.src_w);
    XRequestFieldCard16(client, &stuff.src_h);
    XRequestFieldCard16(client, &stuff.drw_x);
    XRequestFieldCard16(client, &stuff.drw_y);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);
    XRequestFieldCard16(client, &stuff.width);
    XRequestFieldCard16(client, &stuff.height);

static if(XINERAMA){
    if (xvUseXinerama)
        return XineramaXvPutImage(client);
}
    return SingleXvPutImage(client);
}

static if(CONFIG_MITSHM){

private int SingleXvShmPutImage(ClientPtr client)
{
    ShmDescPtr shmdesc = void;
    DrawablePtr pDraw = void;
    XvPortPtr pPort = void;
    XvImagePtr pImage = null;
    GCPtr pGC = void;
    int status = void, size_needed = void, i = void;
    CARD16 width = void, height = void;

    mixin(REQUEST!xvShmPutImageReq);

    mixin(VALIDATE_DRAWABLE_AND_GC!("stuff.drawable", "pDraw", "DixWriteAccess"));
    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    if (!(pPort.pAdaptor.type & XvImageMask) ||
        !(pPort.pAdaptor.type & XvInputMask)) {
        client.errorValue = cast(uint)stuff.port;
        return BadMatch;
    }

    status = XvdiMatchPort(pPort, pDraw);
    if (status != Success) {
        return status;
    }

    for (i = 0; i < pPort.pAdaptor.nImages; i++) {
        if (pPort.pAdaptor.pImages[i].id == stuff.id) {
            pImage = &(pPort.pAdaptor.pImages[i]);
            break;
        }
    }

    if (!pImage)
        return BadMatch;

    status = dixLookupResourceByType(cast(void**) &shmdesc, stuff.shmseg,
                                     ShmSegType, serverClient, DixReadAccess);
    if (status != Success)
        return status;

    width = stuff.width;
    height = stuff.height;
    size_needed = (*pPort.pAdaptor.ddQueryImageAttributes) (pPort, pImage,
                                                              &width, &height,
                                                              null, null);
    if ((size_needed + stuff.offset) > shmdesc.size)
        return BadAccess;

    if ((width < stuff.width) || (height < stuff.height))
        return BadValue;

    status = XvdiPutImage(client, pDraw, pPort, pGC, stuff.src_x, stuff.src_y,
                          stuff.src_w, stuff.src_h, stuff.drw_x,
                          stuff.drw_y, stuff.drw_w, stuff.drw_h, pImage,
                          cast(ubyte*) shmdesc.addr + stuff.offset,
                          stuff.send_event, stuff.width, stuff.height);

    if ((status == Success) && stuff.send_event) {
        xShmCompletionEvent ev = {
            type: cast(ubyte)ShmCompletionCode,
            drawable: stuff.drawable,
            minorEvent: xv_ShmPutImage,
            majorEvent: cast(ubyte)XvReqCode,
            shmseg: stuff.shmseg,
            offset: stuff.offset
        };
        WriteEventsToClient(client, 1, cast(xEvent*) &ev);
    }

    return status;
}

static if(XINERAMA){

}

} /* CONFIG_MITSHM */

private int ProcXvShmPutImage(ClientPtr client)
{
static if(CONFIG_MITSHM){
    mixin(X_REQUEST_HEAD_STRUCT!xvShmPutImageReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.drawable);
    XRequestFieldCard32(client, &stuff.gc);
    XRequestFieldCard32(client, &stuff.shmseg);
    XRequestFieldCard32(client, &stuff.id);
    XRequestFieldCard32(client, &stuff.offset);
    XRequestFieldCard16(client, &stuff.src_x);
    XRequestFieldCard16(client, &stuff.src_y);
    XRequestFieldCard16(client, &stuff.src_w);
    XRequestFieldCard16(client, &stuff.src_h);
    XRequestFieldCard16(client, &stuff.drw_x);
    XRequestFieldCard16(client, &stuff.drw_y);
    XRequestFieldCard16(client, &stuff.drw_w);
    XRequestFieldCard16(client, &stuff.drw_h);
    XRequestFieldCard16(client, &stuff.width);
    XRequestFieldCard16(client, &stuff.height);

static if(XINERAMA){
    if (xvUseXinerama)
        return XineramaXvShmPutImage(client);
}
    return SingleXvShmPutImage(client);
} else {
    return BadImplementation;
} /* CONFIG_MITSHM */
}

mixin __size_assert!(int, INT32.sizeof);

private int ProcXvQueryImageAttributes(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvQueryImageAttributesReq);
    XRequestFieldCard32(client, &stuff.port);
    XRequestFieldCard32(client, &stuff.id);
    XRequestFieldCard16(client, &stuff.width);
    XRequestFieldCard16(client, &stuff.height);

    int size = void, num_planes = void, i = void;
    CARD16 width = void, height = void;
    XvImagePtr pImage = null;
    XvPortPtr pPort = void;

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    for (i = 0; i < pPort.pAdaptor.nImages; i++) {
        if (pPort.pAdaptor.pImages[i].id == stuff.id) {
            pImage = &(pPort.pAdaptor.pImages[i]);
            break;
        }
    }

static if(XvMCExtension) {
    if (!pImage)
        pImage = XvMCFindXvImage(pPort, stuff.id);
}

    if (!pImage)
        return BadMatch;

    num_planes = pImage.num_planes;

    RPCBuffer rpcbuf = { swapped: cast(bool)client.swapped, err_clear: True };

    /* allocating for `offsets` as well as `pitches` in one block */
    /* both having CARD32 * num_planes (actually int32_t put into CARD32) */
    int* offsets = cast(int*)rpcbuf.reserve(2 * num_planes * int.sizeof).ptr;
    if (!offsets)
        return BadAlloc;
    int* pitches = offsets + num_planes;

    width = stuff.width;
    height = stuff.height;

    size = (*pPort.pAdaptor.ddQueryImageAttributes) (pPort, pImage,
                                                       &width, &height, offsets,
                                                       pitches);

    xvQueryImageAttributesReply reply = {
        num_planes: num_planes,
        width: width,
        height: height,
        data_size: size
    };

    if (client.swapped) {
        /* needed here, because ddQueryImageAttributes() directly wrote into
           our rpcbuf area */
        SwapLongs(cast(CARD32*) offsets, rpcbuf.writedSizeUnits);
    }

    mixin(X_REPLY_FIELD_CARD32!"num_planes");
    mixin(X_REPLY_FIELD_CARD32!"data_size");
    XReplyFieldCard16(client, &reply.width);
    XReplyFieldCard16(client, &reply.height);

    return mixin(X_SEND_REPLY_WITH_RPCBUF!("client", "reply", "rpcbuf"));
}

private int ProcXvListImageFormats(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_STRUCT!xvListImageFormatsReq);
    XRequestFieldCard32(client, &stuff.port);

    XvPortPtr pPort = void;
    XvImagePtr pImage = void;
    int i = void;

    mixin(VALIDATE_XV_PORT!("stuff.port", "pPort", "DixReadAccess"));

    pImage = pPort.pAdaptor.pImages;

    RPCBuffer rpcbuf = { swapped: cast(bool)client.swapped, err_clear: True };

    for (i = 0; i < pPort.pAdaptor.nImages; i++, pImage++) {
        /* xvImageFormatInfo */
        rpcbuf.writeCard32(pImage.id);
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.type);
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.byte_order);
        rpcbuf.reserve(CARD16.sizeof); /* pad1; */
        rpcbuf.writeBinaryPad(pImage.guid.ptr, 16);
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.bits_per_pixel);
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.num_planes);
        rpcbuf.reserve(CARD16.sizeof); /* pad2; */
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.depth);
        rpcbuf.reserve(((CARD8).sizeof+CARD16.sizeof)); /* pad3, pad4 */
        rpcbuf.writeCard32(pImage.red_mask);
        rpcbuf.writeCard32(pImage.green_mask);
        rpcbuf.writeCard32(pImage.blue_mask);
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.format);
        rpcbuf.reserve(((CARD8).sizeof+CARD16.sizeof)); /* pad5, pad6 */
        rpcbuf.writeCard32(pImage.y_sample_bits);
        rpcbuf.writeCard32(pImage.u_sample_bits);
        rpcbuf.writeCard32(pImage.v_sample_bits);
        rpcbuf.writeCard32(pImage.horz_y_period);
        rpcbuf.writeCard32(pImage.horz_u_period);
        rpcbuf.writeCard32(pImage.horz_v_period);
        rpcbuf.writeCard32(pImage.vert_y_period);
        rpcbuf.writeCard32(pImage.vert_u_period);
        rpcbuf.writeCard32(pImage.vert_v_period);
        rpcbuf.writeBinaryPad(pImage.component_order.ptr, 32);
        rpcbuf.writeCard8(cast(ubyte)cast(ubyte)pImage.scanline_order);
        rpcbuf.reserve(CARD8.sizeof+CARD16.sizeof+CARD32.sizeof*32); /* pad7, pad8, pad9, pad10 */
    }

    /* use rpc.wpos here, in order to get how much we've really written */
    if (rpcbuf.wpos != (pPort.pAdaptor.nImages*sz_xvImageFormatInfo))
        LogMessage(X_WARNING, "ProcXvListImageFormats() payload_len mismatch: %llu but shoud be %d\n",
                   cast(ulong)rpcbuf.wpos, (pPort.pAdaptor.nImages*sz_xvImageFormatInfo));

    xvListImageFormatsReply reply = {
        num_formats: pPort.pAdaptor.nImages,
    };

    mixin(X_REPLY_FIELD_CARD32!"num_formats");

    return mixin(X_SEND_REPLY_WITH_RPCBUF!("client", "reply", "rpcbuf"));
}

int ProcXvDispatch(ClientPtr client)
{
    mixin(REQUEST!xReq);

    UpdateCurrentTime();

    switch (stuff.data) {
        case xv_QueryExtension:
            return ProcXvQueryExtension(client);
        case xv_QueryAdaptors:
            return ProcXvQueryAdaptors(client);
        case xv_QueryEncodings:
            return ProcXvQueryEncodings(client);
        case xv_GrabPort:
            return ProcXvGrabPort(client);
        case xv_UngrabPort:
            return ProcXvUngrabPort(client);
        case xv_PutVideo:
            return ProcXvPutVideo(client);
        case xv_PutStill:
            return ProcXvPutStill(client);
        case xv_GetVideo:
            return ProcXvGetVideo(client);
        case xv_GetStill:
            return ProcXvGetStill(client);
        case xv_StopVideo:
            return ProcXvStopVideo(client);
        case xv_SelectVideoNotify:
            return ProcXvSelectVideoNotify(client);
        case xv_SelectPortNotify:
            return ProcXvSelectPortNotify(client);
        case xv_QueryBestSize:
            return ProcXvQueryBestSize(client);
        case xv_SetPortAttribute:
            return ProcXvSetPortAttribute(client);
        case xv_GetPortAttribute:
            return ProcXvGetPortAttribute(client);
        case xv_QueryPortAttributes:
            return ProcXvQueryPortAttributes(client);
        case xv_ListImageFormats:
            return ProcXvListImageFormats(client);
        case xv_QueryImageAttributes:
            return ProcXvQueryImageAttributes(client);
        case xv_PutImage:
            return ProcXvPutImage(client);
        case xv_ShmPutImage:
            return ProcXvShmPutImage(client);
        default:
            return BadRequest;
    }
}

static if(XINERAMA){
private int XineramaXvStopVideo(ClientPtr client)
{
    int result = void;
    PanoramiXRes* draw = void, port = void;

    mixin(REQUEST!xvStopVideoReq);

    result = dixLookupResourceByClass(cast(void**) &draw, stuff.drawable,
                                      XRC_DRAWABLE, client, DixWriteAccess);
    if (result != Success)
        return (result == BadValue) ? BadDrawable : result;

    result = dixLookupResourceByType(cast(void**) &port, stuff.port,
                                     cast(uint)XvXRTPort, client, DixReadAccess);
    if (result != Success)
        return result;

    mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
        if (port.info[walkScreenIdx].id) {
            stuff.drawable = cast(uint)draw.info[walkScreenIdx].id;
            stuff.port = port.info[walkScreenIdx].id;
            result = SingleXvStopVideo(client);
        }
    }));

    return result;
}

private int XineramaXvSetPortAttribute(ClientPtr client)
{
    mixin(REQUEST!xvSetPortAttributeReq);
    PanoramiXRes* port = void;
    int result = void;

    result = dixLookupResourceByType(cast(void**) &port, stuff.port,
                                     cast(uint)XvXRTPort, client, DixReadAccess);
    if (result != Success)
        return result;

    mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
        if (port.info[walkScreenIdx].id) {
            stuff.port = port.info[walkScreenIdx].id;
            result = SingleXvSetPortAttribute(client);
        }
    }));

    return result;
}

static if(CONFIG_MITSHM){
private int XineramaXvShmPutImage(ClientPtr client)
{
    mixin(REQUEST!xvShmPutImageReq);
    PanoramiXRes* draw = void, gc = void, port = void;
    Bool send_event = void;
    Bool isRoot = void;
    int result = void, x = void, y = void;

    send_event = stuff.send_event;

    result = dixLookupResourceByClass(cast(void**) &draw, stuff.drawable,
                                      XRC_DRAWABLE, client, DixWriteAccess);
    if (result != Success)
        return (result == BadValue) ? BadDrawable : result;

    result = dixLookupResourceByType(cast(void**) &gc, stuff.gc,
                                     XRT_GC, client, DixReadAccess);
    if (result != Success)
        return result;

    result = dixLookupResourceByType(cast(void**) &port, stuff.port,
                                     cast(uint)XvXRTPort, client, DixReadAccess);
    if (result != Success)
        return result;

    isRoot = (draw.type == XRT_WINDOW) && draw.u.win.root;

    x = stuff.drw_x;
    y = stuff.drw_y;

    mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
        if (port.info[walkScreenIdx].id) {
            stuff.drawable = cast(uint)draw.info[walkScreenIdx].id;
            stuff.port = port.info[walkScreenIdx].id;
            stuff.gc = cast(uint)gc.info[walkScreenIdx].id;
            stuff.drw_x = cast(short)x;
            stuff.drw_y = cast(short)y;
            if (isRoot) {
                stuff.drw_x -= walkScreen.x;
                stuff.drw_y -= walkScreen.y;
            }
            stuff.send_event = (send_event && !walkScreenIdx) ? 1 : 0;

            result = SingleXvShmPutImage(client);
        }
    }));

    return result;
}
} else { /* CONFIG_MITSHM */
enum XineramaXvShmPutImage = ProcXvShmPutImage;
} /* CONFIG_MITSHM */

private int XineramaXvPutImage(ClientPtr client)
{
    mixin(REQUEST!xvPutImageReq);
    PanoramiXRes* draw = void, gc = void, port = void;
    Bool isRoot = void;
    int result = void, x = void, y = void;

    result = dixLookupResourceByClass(cast(void**) &draw, stuff.drawable,
                                      XRC_DRAWABLE, client, DixWriteAccess);
    if (result != Success)
        return (result == BadValue) ? BadDrawable : result;

    result = dixLookupResourceByType(cast(void**) &gc, stuff.gc,
                                     XRT_GC, client, DixReadAccess);
    if (result != Success)
        return result;

    result = dixLookupResourceByType(cast(void**) &port, stuff.port,
                                     cast(uint)XvXRTPort, client, DixReadAccess);
    if (result != Success)
        return result;

    isRoot = (draw.type == XRT_WINDOW) && draw.u.win.root;

    x = stuff.drw_x;
    y = stuff.drw_y;

    mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
        if (port.info[walkScreenIdx].id) {
            stuff.drawable = cast(uint)draw.info[walkScreenIdx].id;
            stuff.port = port.info[walkScreenIdx].id;
            stuff.gc = cast(uint)gc.info[walkScreenIdx].id;
            stuff.drw_x = cast(short)x;
            stuff.drw_y = cast(short)y;
            if (isRoot) {
                stuff.drw_x -= walkScreen.x;
                stuff.drw_y -= walkScreen.y;
            }

            result = SingleXvPutImage(client);
        }
    }));

    return result;
}

private int XineramaXvPutVideo(ClientPtr client)
{
    mixin(REQUEST!xvPutImageReq);
    PanoramiXRes* draw = void, gc = void, port = void;
    Bool isRoot = void;
    int result = void, x = void, y = void;

    result = dixLookupResourceByClass(cast(void**) &draw, stuff.drawable,
                                      XRC_DRAWABLE, client, DixWriteAccess);
    if (result != Success)
        return (result == BadValue) ? BadDrawable : result;

    result = dixLookupResourceByType(cast(void**) &gc, stuff.gc,
                                     XRT_GC, client, DixReadAccess);
    if (result != Success)
        return result;

    result = dixLookupResourceByType(cast(void**) &port, stuff.port,
                                     cast(uint)XvXRTPort, client, DixReadAccess);
    if (result != Success)
        return result;

    isRoot = (draw.type == XRT_WINDOW) && draw.u.win.root;

    x = stuff.drw_x;
    y = stuff.drw_y;

    mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
        if (port.info[walkScreenIdx].id) {
            stuff.drawable = cast(uint)draw.info[walkScreenIdx].id;
            stuff.port = port.info[walkScreenIdx].id;
            stuff.gc = cast(uint)gc.info[walkScreenIdx].id;
            stuff.drw_x = cast(short)x;
            stuff.drw_y = cast(short)y;
            if (isRoot) {
                stuff.drw_x -= walkScreen.x;
                stuff.drw_y -= walkScreen.y;
            }

            result = SingleXvPutVideo(client);
        }
    }));

    return result;
}

private int XineramaXvPutStill(ClientPtr client)
{
    mixin(REQUEST!xvPutImageReq);
    PanoramiXRes* draw = void, gc = void, port = void;
    Bool isRoot = void;
    int result = void, x = void, y = void;

    result = dixLookupResourceByClass(cast(void**) &draw, stuff.drawable,
                                      XRC_DRAWABLE, client, DixWriteAccess);
    if (result != Success)
        return (result == BadValue) ? BadDrawable : result;

    result = dixLookupResourceByType(cast(void**) &gc, stuff.gc,
                                     XRT_GC, client, DixReadAccess);
    if (result != Success)
        return result;

    result = dixLookupResourceByType(cast(void**) &port, stuff.port,
                                     cast(uint)XvXRTPort, client, DixReadAccess);
    if (result != Success)
        return result;

    isRoot = (draw.type == XRT_WINDOW) && draw.u.win.root;

    x = stuff.drw_x;
    y = stuff.drw_y;

    mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
        if (port.info[walkScreenIdx].id) {
            stuff.drawable = cast(uint)draw.info[walkScreenIdx].id;
            stuff.port = port.info[walkScreenIdx].id;
            stuff.gc = cast(uint)gc.info[walkScreenIdx].id;
            stuff.drw_x = cast(short)x;
            stuff.drw_y = cast(short)y;
            if (isRoot) {
                stuff.drw_x -= walkScreen.x;
                stuff.drw_y -= walkScreen.y;
            }
            result = cast(short)SingleXvPutStill(client);
        }
    }));

    return result;
}

private Bool isImageAdaptor(XvAdaptorPtr pAdapt)
{
    return (pAdapt.type & XvImageMask) && (pAdapt.nImages > 0);
}

private Bool hasOverlay(XvAdaptorPtr pAdapt)
{
    int i = void;

    for (i = 0; i < pAdapt.nAttributes; i++)
        if (!strcmp(pAdapt.pAttributes[i].name, "XV_COLORKEY"))
            return True;
    return False;
}

private XvAdaptorPtr matchAdaptor(ScreenPtr pScreen, XvAdaptorPtr refAdapt, Bool isOverlay)
{
    int i = void;
    XvScreenPtr xvsp = cast(_XvScreenRec*)dixLookupPrivate(&pScreen.devPrivates, XvGetScreenKey());
    /* Do not try to go on if xv is not supported on this screen */
    if (xvsp is null)
        return null;

    /* if the adaptor has the same name it's a perfect match */
    for (i = 0; i < xvsp.nAdaptors; i++) {
        XvAdaptorPtr pAdapt = xvsp.pAdaptors + i;

        if (!strcmp(refAdapt.name, pAdapt.name))
            return pAdapt;
    }

    /* otherwise we only look for XvImage adaptors */
    if (!isImageAdaptor(refAdapt))
        return null;

    /* prefer overlay/overlay non-overlay/non-overlay pairing */
    for (i = 0; i < xvsp.nAdaptors; i++) {
        XvAdaptorPtr pAdapt = xvsp.pAdaptors + i;

        if (isImageAdaptor(pAdapt) && isOverlay == hasOverlay(pAdapt))
            return pAdapt;
    }

    /* but we'll take any XvImage pairing if we can get it */
    for (i = 0; i < xvsp.nAdaptors; i++) {
        XvAdaptorPtr pAdapt = xvsp.pAdaptors + i;

        if (isImageAdaptor(pAdapt))
            return pAdapt;
    }
    return null;
}

void XineramifyXv()
{
    XvScreenPtr xvsp0 = cast(_XvScreenRec*)dixLookupPrivate(&(dixGetMasterScreen().devPrivates), XvGetScreenKey());
    XvAdaptorPtr[MAXSCREENS] MatchingAdaptors = void;
    int i = void;

    XvXRTPort = CreateNewResourceType(&XineramaDeleteResource, "XvXRTPort");

    if (!xvsp0 || !XvXRTPort)
        return;
    SetResourceTypeErrorValue(cast(uint)XvXRTPort, _XvBadPort);

    for (i = 0; i < xvsp0.nAdaptors; i++) {
        Bool isOverlay = void;
        XvAdaptorPtr refAdapt = xvsp0.pAdaptors + i;

        if (!(refAdapt.type & XvInputMask))
            continue;

        MatchingAdaptors[0] = refAdapt;
        isOverlay = hasOverlay(refAdapt);

        mixin(XINERAMA_FOR_EACH_SCREEN_FORWARD_SKIP0!(q{
            MatchingAdaptors[walkScreenIdx] = matchAdaptor(walkScreen, refAdapt, isOverlay);
        }));

        /* now create a resource for each port */
        for (int j = 0; j < refAdapt.nPorts; j++) {
            PanoramiXRes* port = cast(PanoramiXRes*) cast(PanoramiXRes*) calloc(1, PanoramiXRes.sizeof);

            if (!port)
                break;

            mixin(XINERAMA_FOR_EACH_SCREEN_BACKWARD!(q{
                if (MatchingAdaptors[walkScreenIdx] && (MatchingAdaptors[walkScreenIdx].nPorts > j))
                    port.info[walkScreenIdx].id = cast(int)(MatchingAdaptors[walkScreenIdx].base_id + j);
                else
                    port.info[walkScreenIdx].id = 0;
            }));

            AddResource(cast(uint)port.info[0].id, cast(uint)XvXRTPort, port);
        }
    }

    xvUseXinerama = 1;
}
} /* XINERAMA */
