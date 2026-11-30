module composite.compalloc;
@nogc nothrow:
extern(C): __gshared:
/*
 * Copyright (c) 2006, Oracle and/or its affiliates.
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
 * Copyright © 2003 Keith Packard
 *
 * Permission to use, copy, modify, distribute, and sell this software and its
 * documentation for any purpose is hereby granted without fee, provided that
 * the above copyright notice appear in all copies and that both that
 * copyright notice and this permission notice appear in supporting
 * documentation, and that the name of Keith Packard not be used in
 * advertising or publicity pertaining to distribution of the software without
 * specific, written prior permission.  Keith Packard makes no
 * representations about the suitability of this software for any purpose.  It
 * is provided "as is" without express or implied warranty.
 *
 * KEITH PACKARD DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE,
 * INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS, IN NO
 * EVENT SHALL KEITH PACKARD BE LIABLE FOR ANY SPECIAL, INDIRECT OR
 * CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE,
 * DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
 * TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
 * PERFORMANCE OF THIS SOFTWARE.
 */

import build.dix_config;

// //import stdbool;

import dix.resource_priv;
import os.bug_priv;
import Xext.damage.damageext_priv;

import composite.compint;
import composite.compwindow;
import externs.X11.extensions.composite_;
import externs.X11.extensions.render_;
import dix.resource;
import miext.damage.damage_;
import dix.gc;
import render.picture;
import dix.dixutils;
import externs.X11.extensions.render_;
import dix.picture;
import dix.dispatch;

private Bool compScreenUpdate(ClientPtr pClient, void* closure)
{
    ScreenPtr pScreen = cast(ScreenPtr)closure;
    CompScreenPtr cs = mixin(GetCompScreen!("pScreen"));

    // //compCheckTree(pScreen);
    compPaintChildrenToWindow(pScreen.root);

    /* Next damage will restore the worker */
    cs.pendingScreenUpdate = False;
    return True;
}

void compMarkAncestors(WindowPtr pWin)
{
    pWin = pWin.parent;
    while (pWin) {
        if (pWin.damagedDescendants)
            return;
        pWin.damagedDescendants = True;
        pWin = pWin.parent;
    }
}

private void compReportDamage(DamagePtr pDamage, RegionPtr pRegion, void* closure)
{
    WindowPtr pWin = cast(WindowPtr) closure;
    ScreenPtr pScreen = pWin.drawable.pScreen;
    CompScreenPtr cs = mixin(GetCompScreen!("pScreen"));
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));

    if (!cs.pendingScreenUpdate) {
        QueueWorkProc(&compScreenUpdate, server.serverClient, pScreen);
        cs.pendingScreenUpdate = True;
    }
    cw.damaged = True;

    compMarkAncestors(pWin);
}

private void compDestroyDamage(DamagePtr pDamage, void* closure)
{
    WindowPtr pWin = cast(WindowPtr) closure;
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));

    cw.damage = null;
    cw.damaged = 0;
    cw.damageRegistered = 0;
}

private Bool compMarkWindows(WindowPtr pWin, WindowPtr* ppLayerWin)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;
    WindowPtr pLayerWin = pWin;

    if (!pWin.viewable)
        return False;

    (*pScreen.MarkOverlappedWindows) (pWin, pWin, &pLayerWin);
    (*pScreen.MarkWindow) (pLayerWin.parent);

    *ppLayerWin = pLayerWin;

    return True;
}

private void compHandleMarkedWindows(WindowPtr pWin, WindowPtr pLayerWin)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;

    (*pScreen.ValidateTree) (pLayerWin.parent, pLayerWin, VTKind.Other);
    (*pScreen.HandleExposures) (pLayerWin.parent);
    if (pScreen.PostValidateTree)
        (*pScreen.PostValidateTree) (pLayerWin.parent, pLayerWin, VTKind.Other);
}

/*
 * Redirect one window for one client
 */
int compRedirectWindow(ClientPtr pClient, WindowPtr pWin, int update)
{
    mixin(BUG_RETURN_VAL!("!pClient", "BadMatch"));

    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));
    CompScreenPtr cs = mixin(GetCompScreen!("pWin.drawable.pScreen"));
    WindowPtr pLayerWin = void;
    Bool anyMarked = False;
    int status = Success;

    if (pWin == cs.pOverlayWin) {
        return Success;
    }

    if (!pWin.parent)
        return BadMatch;

    /*
     * Only one Manual update is allowed
     */
    if (cw && update == CompositeRedirectManual)
        for (CompClientWindowPtr ccw = cw.clients; ccw; ccw = ccw.next)
            if (ccw.update == CompositeRedirectManual)
                return BadAccess;

    /*
     * Allocate per-client per-window structure
     * The client *could* allocate multiple, but while supported,
     * it is not expected to be common
     */
    CompClientWindowPtr ccw = cast(CompClientWindowRec*) calloc(1, CompClientWindowRec.sizeof);
    if (!ccw)
        return BadAlloc;
    ccw.id = FakeClientID(pClient.index);
    ccw.update = update;
    /*
     * Now make sure there's a per-window structure to hang this from
     */
    if (!cw) {
        cw = cast(CompWindowRec*) calloc(1, CompWindowRec.sizeof);
        if (!cw) {
            free(ccw);
            return BadAlloc;
        }
        cw.damage = DamageCreate(&compReportDamage,
                                  &compDestroyDamage,
                                  DamageReportLevel.NonEmpty,
                                  False, pWin.drawable.pScreen, pWin);
        if (!cw.damage) {
            free(ccw);
            free(cw);
            return BadAlloc;
        }

        anyMarked = compMarkWindows(pWin, &pLayerWin);

        RegionNull(&cw.borderClip);
        cw.update = CompositeRedirectAutomatic;
        cw.clients = null;
        cw.oldx = COMP_ORIGIN_INVALID;
        cw.oldy = COMP_ORIGIN_INVALID;
        cw.damageRegistered = False;
        cw.damaged = False;
        cw.pOldPixmap = NullPixmap;
        dixSetPrivate(&pWin.devPrivates, CompWindowPrivateKey, cw);
    }
    ccw.next = cw.clients;
    cw.clients = ccw;
    if (!AddResource(cast(uint)ccw.id, CompositeClientWindowType, pWin))
        return BadAlloc;
    if (ccw.update == CompositeRedirectManual) {
        if (!anyMarked)
            anyMarked = compMarkWindows(pWin, &pLayerWin);

        if (cw.damageRegistered) {
            DamageUnregister(cw.damage);
            cw.damageRegistered = False;
        }
        cw.update = CompositeRedirectManual;
    }
    else if (cw.update == CompositeRedirectAutomatic && !cw.damageRegistered) {
        if (!anyMarked)
            anyMarked = compMarkWindows(pWin, &pLayerWin);
    }

    if (!compCheckRedirect(pWin)) {
        FreeResource(cast(uint)ccw.id, X11_RESTYPE_NONE);
        status = BadAlloc;
    }

    if (anyMarked)
        compHandleMarkedWindows(pWin, pLayerWin);

    return status;
}

void compRestoreWindow(WindowPtr pWin, PixmapPtr pPixmap)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;
    WindowPtr pParent = pWin.parent;

    if (pParent.drawable.depth == pWin.drawable.depth) {
        GCPtr pGC = GetScratchGC(pWin.drawable.depth, pScreen);
        int bw = pWin.borderWidth;
        int x = bw;
        int y = bw;
        int w = pWin.drawable.width;
        int h = pWin.drawable.height;

        if (pGC) {
            ChangeGCVal val = void;

            val.val = IncludeInferiors;
            ChangeGC(null, pGC, cast(uint)GCSubwindowMode, &val);
            ValidateGC(&pWin.drawable, pGC);
            cast(void) (*pGC.ops.CopyArea) (&pPixmap.drawable,
                                   &pWin.drawable, pGC, x, y, w, h, 0, 0);
            FreeScratchGC(pGC);
        }
    }
}

/*
 * Free one of the per-client per-window resources, clearing
 * redirect and the per-window pointer as appropriate
 */
void compFreeClientWindow(WindowPtr pWin, XID id)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));
    Bool anyMarked = False;
    WindowPtr pLayerWin = void;
    PixmapPtr pPixmap = null;

    if (!cw)
        return;
    for ({CompClientWindowPtr* prev = &cw.clients; CompClientWindowPtr ccw = void;}
                    ((ccw = *prev) !is null); prev = &ccw.next) {
        if (ccw.id == id) {
            *prev = ccw.next;
            if (ccw.update == CompositeRedirectManual)
                cw.update = CompositeRedirectAutomatic;
            free(ccw);
            break;
        }
    }
    if (!cw.clients) {
        anyMarked = compMarkWindows(pWin, &pLayerWin);

        if (pWin.redirectDraw != RedirectDraw.None) {
            pPixmap = (*pScreen.GetWindowPixmap) (pWin);
            compSetParentPixmap(pWin);
        }

        if (cw.damage)
            DamageDestroy(cw.damage);

        RegionUninit(&cw.borderClip);

        dixSetPrivate(&pWin.devPrivates, CompWindowPrivateKey, null);
        free(cw);
    }
    else if (cw.update == CompositeRedirectAutomatic &&
             !cw.damageRegistered && pWin.redirectDraw != RedirectDraw.None) {
        anyMarked = compMarkWindows(pWin, &pLayerWin);

        DamageRegister(&pWin.drawable, cw.damage);
        cw.damageRegistered = True;
        pWin.redirectDraw = RedirectDraw.Automatic;
        DamageDamageRegion(&pWin.drawable, &pWin.borderSize);
    }

    if (anyMarked)
        compHandleMarkedWindows(pWin, pLayerWin);

    if (pPixmap) {
        compRestoreWindow(pWin, pPixmap);
        dixDestroyPixmap(pPixmap, 0);
    }
}

/*
 * This is easy, just free the appropriate resource.
 */

int compUnredirectWindow(ClientPtr pClient, WindowPtr pWin, int update)
{
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));

    mixin(BUG_RETURN_VAL!("!pClient", "BadValue"));

    if (!cw)
        return BadValue;

    for (CompClientWindowPtr ccw = cw.clients; ccw; ccw = ccw.next)
        if (ccw.update == update && dixClientIdForXID(ccw.id) == pClient.index) {
            FreeResource(cast(uint)ccw.id, X11_RESTYPE_NONE);
            return Success;
        }
    return BadValue;
}

/*
 * Redirect all subwindows for one client
 */

int compRedirectSubwindows(ClientPtr pClient, WindowPtr pWin, int update)
{
    CompSubwindowsPtr csw = mixin(GetCompSubwindows!("pWin"));

    /*
     * Only one Manual update is allowed
     */
    if (csw && update == CompositeRedirectManual)
        for (CompClientWindowPtr ccw = csw.clients; ccw; ccw = ccw.next)
            if (ccw.update == CompositeRedirectManual)
                return BadAccess;
    /*
     * Allocate per-client per-window structure
     * The client *could* allocate multiple, but while supported,
     * it is not expected to be common
     */
    CompClientWindowPtr ccw = cast(CompClientWindowRec*) calloc(1, CompClientWindowRec.sizeof);
    if (!ccw)
        return BadAlloc;
    ccw.id = FakeClientID(pClient.index);
    ccw.update = update;
    /*
     * Now make sure there's a per-window structure to hang this from
     */
    if (!csw) {
        csw = cast(CompSubwindowsRec*) calloc(1, CompSubwindowsRec.sizeof);
        if (!csw) {
            free(ccw);
            return BadAlloc;
        }
        csw.update = CompositeRedirectAutomatic;
        csw.clients = null;
        dixSetPrivate(&pWin.devPrivates, CompSubwindowsPrivateKey, csw);
    }
    /*
     * Redirect all existing windows
     */
    for (WindowPtr pChild = pWin.lastChild; pChild; pChild = pChild.prevSib) {
        int ret = compRedirectWindow(pClient, pChild, update);

        if (ret != Success) {
            for (WindowPtr pSib = pChild.nextSib; pSib; pSib = pSib.nextSib)
                cast(void) compUnredirectWindow(pClient, pSib, update);
            if (!csw.clients) {
                free(csw);
                dixSetPrivate(&pWin.devPrivates, CompSubwindowsPrivateKey, null);
            }
            free(ccw);
            return ret;
        }
    }
    /*
     * Hook into subwindows list
     */
    ccw.next = csw.clients;
    csw.clients = ccw;
    if (!AddResource(cast(uint)ccw.id, CompositeClientSubwindowsType, pWin))
        return BadAlloc;
    if (ccw.update == CompositeRedirectManual) {
        csw.update = CompositeRedirectManual;
        /*
         * tell damage extension that damage events for this client are
         * critical output
         */
        DamageExtSetCritical(pClient, true);
        pWin.inhibitBGPaint = True;
    }
    return Success;
}

/*
 * Free one of the per-client per-subwindows resources,
 * which frees one redirect per subwindow
 */
void compFreeClientSubwindows(WindowPtr pWin, XID id)
{
    CompSubwindowsPtr csw = mixin(GetCompSubwindows!("pWin"));

    if (!csw)
        return;
    for ({CompClientWindowPtr* prev = &csw.clients; CompClientWindowPtr ccw = void;}
                    ((ccw = *prev) !is null); prev = &ccw.next) {
        if (ccw.id == id) {
            ClientPtr pClient = dixClientForXID(id);

            *prev = ccw.next;
            if (ccw.update == CompositeRedirectManual) {
                /*
                 * tell damage extension that damage events for this client are
                 * critical output
                 */
                DamageExtSetCritical(pClient, false);
                csw.update = CompositeRedirectAutomatic;
                pWin.inhibitBGPaint = False;
                if (pWin.mapped)
                    (*pWin.drawable.pScreen.ClearToBackground) (pWin, 0, 0, 0,
                                                                  0, True);
            }

            /*
             * Unredirect all existing subwindows
             */
            for (WindowPtr pChild = pWin.lastChild;
                    pChild; pChild = pChild.prevSib)
                cast(void) compUnredirectWindow(pClient, pChild, ccw.update);

            free(ccw);
            break;
        }
    }

    /*
     * Check if all of the per-client records are gone
     */
    if (!csw.clients) {
        dixSetPrivate(&pWin.devPrivates, CompSubwindowsPrivateKey, null);
        free(csw);
    }
}

/*
 * This is easy, just free the appropriate resource.
 */

int compUnredirectSubwindows(ClientPtr pClient, WindowPtr pWin, int update)
{
    CompSubwindowsPtr csw = mixin(GetCompSubwindows!("pWin"));

    if (!csw)
        return BadValue;
    for (CompClientWindowPtr ccw = csw.clients; ccw; ccw = ccw.next)
        if (ccw.update == update && dixClientIdForXID(ccw.id) == pClient.index) {
            FreeResource(cast(uint)ccw.id, X11_RESTYPE_NONE);
            return Success;
        }
    return BadValue;
}

/*
 * Add redirection information for one subwindow (during reparent)
 */

int compRedirectOneSubwindow(WindowPtr pParent, WindowPtr pWin)
{
    CompSubwindowsPtr csw = mixin(GetCompSubwindows!("pParent"));

    if (!csw)
        return Success;
    for (CompClientWindowPtr ccw = csw.clients; ccw; ccw = ccw.next) {
        int ret = compRedirectWindow(dixClientForXID(ccw.id),
                                     pWin, ccw.update);
        if (ret != Success)
            return ret;
    }
    return Success;
}

/*
 * Remove redirection information for one subwindow (during reparent)
 */

int compUnredirectOneSubwindow(WindowPtr pParent, WindowPtr pWin)
{
    CompSubwindowsPtr csw = mixin(GetCompSubwindows!("pParent"));

    if (!csw)
        return Success;
    for (CompClientWindowPtr ccw = csw.clients; ccw; ccw = ccw.next) {
        int ret = compUnredirectWindow(dixClientForXID(ccw.id),
                                       pWin, ccw.update);
        if (ret != Success)
            return ret;
    }
    return Success;
}

private uint compGetBackgroundState(WindowPtr pWin)
{
    while (pWin.backgroundState == ParentRelative)
        pWin = pWin.parent;

    return pWin.backgroundState;
}

private PixmapPtr compNewPixmap(WindowPtr pWin, int x, int y, int w, int h)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;
    WindowPtr pParent = pWin.parent;
    PixmapPtr pPixmap = void;

    pPixmap = (*pScreen.CreatePixmap) (pScreen, w, h, pWin.drawable.depth,
                                        CREATE_PIXMAP_USAGE_BACKING_PIXMAP);

    if (!pPixmap)
        return null;

    pPixmap.screen_x = cast(short)x;
    pPixmap.screen_y = cast(short)y;

    /*
     * Copy bits from the parent into the new pixmap so that it will
     * have "reasonable" contents in case for background None areas.
     *
     * This can be very expensive, so we only do it when we absolutely have to.
     */

    if (pParent.drawable.depth == pWin.drawable.depth) {
        GCPtr pGC = GetScratchGC(pWin.drawable.depth, pScreen);

        if (pGC) {
            ChangeGCVal val = void;

            val.val = IncludeInferiors;
            ChangeGC(null, pGC, cast(uint)GCSubwindowMode, &val);
            ValidateGC(&pPixmap.drawable, pGC);
            cast(void) (*pGC.ops.CopyArea) (&pParent.drawable,
                                          &pPixmap.drawable,
                                          pGC,
                                          x - pParent.drawable.x,
                                          y - pParent.drawable.y,
                                          w, h, 0, 0);
            FreeScratchGC(pGC);
        }
    }
    else if (compGetBackgroundState(pWin) == None) {
        PictFormatPtr pSrcFormat = PictureWindowFormat(pParent);
        PictFormatPtr pDstFormat = PictureWindowFormat(pWin);
        XID inferiors = IncludeInferiors;
        int error = void;

        PicturePtr pSrcPicture = CreatePicture(None,
                                               &pParent.drawable,
                                               pSrcFormat,
                                               CPSubwindowMode,
                                               &inferiors,
                                               server.serverClient, &error);

        PicturePtr pDstPicture = CreatePicture(0,
                                               &pPixmap.drawable,
                                               pDstFormat,
                                               0, null,
                                               server.serverClient, &error);

        if (pSrcPicture && pDstPicture) {
            CompositePicture(PictOpSrc,
                             pSrcPicture,
                             null,
                             pDstPicture,
                             cast(short)(x - pParent.drawable.x),
                             cast(short)(y - pParent.drawable.y), 0, 0, 0, 0, cast(ushort)w, cast(ushort)h);
        }
        if (pSrcPicture)
            FreePicture(pSrcPicture, 0);
        if (pDstPicture)
            FreePicture(pDstPicture, 0);
    }
    return pPixmap;
}

Bool compAllocPixmap(WindowPtr pWin)
{
    int bw = pWin.borderWidth;
    int x = pWin.drawable.x - bw;
    int y = pWin.drawable.y - bw;
    int w = pWin.drawable.width + (bw << 1);
    int h = pWin.drawable.height + (bw << 1);
    PixmapPtr pPixmap = compNewPixmap(pWin, x, y, w, h);
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));
    Bool status = void;

    if (!pPixmap) {
        status = False;
        goto out_;
    }
    if (cw.update == CompositeRedirectAutomatic)
        pWin.redirectDraw = RedirectDraw.Automatic;
    else
        pWin.redirectDraw = RedirectDraw.Manual;

    compSetPixmap(pWin, pPixmap, bw);
    cw.oldx = COMP_ORIGIN_INVALID;
    cw.oldy = COMP_ORIGIN_INVALID;
    cw.damageRegistered = False;
    if (cw.update == CompositeRedirectAutomatic) {
        DamageRegister(&pWin.drawable, cw.damage);
        cw.damageRegistered = True;
    }
    status = True;

out_:
    /* Make sure our borderClip is up to date */
    RegionUninit(&cw.borderClip);
    RegionCopy(&cw.borderClip, &pWin.borderClip);
    cw.borderClipX = pWin.drawable.x;
    cw.borderClipY = pWin.drawable.y;

    return status;
}

void compSetParentPixmap(WindowPtr pWin)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;
    PixmapPtr pParentPixmap = void;
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));

    if (cw.damageRegistered) {
        DamageUnregister(cw.damage);
        cw.damageRegistered = False;
        DamageEmpty(cw.damage);
    }
    /*
     * Move the parent-constrained border clip region back into
     * the window so that ValidateTree will handle the unmap
     * case correctly.  Unmap adds the window borderClip to the
     * parent exposed area; regions beyond the parent cause crashes
     */
    RegionCopy(&pWin.borderClip, &cw.borderClip);
    pParentPixmap = (*pScreen.GetWindowPixmap) (pWin.parent);
    pWin.redirectDraw = RedirectDraw.None;
    compSetPixmap(pWin, pParentPixmap, pWin.borderWidth);
}

/*
 * Make sure the pixmap is the right size and offset.  Allocate a new
 * pixmap to change size, adjust origin to change offset, leaving the
 * old pixmap in cw->pOldPixmap so bits can be recovered
 */
Bool compReallocPixmap(WindowPtr pWin, int draw_x, int draw_y, uint w, uint h, int bw)
{
    ScreenPtr pScreen = pWin.drawable.pScreen;
    PixmapPtr pOld = (*pScreen.GetWindowPixmap) (pWin);
    PixmapPtr pNew = void;
    CompWindowPtr cw = mixin(GetCompWindow!("pWin"));
    int pix_x = void, pix_y = void;
    int pix_w = void, pix_h = void;

    assert(cw);
    assert(pWin.redirectDraw != RedirectDraw.None);
    cw.oldx = pOld.screen_x;
    cw.oldy = pOld.screen_y;
    pix_x = draw_x - bw;
    pix_y = draw_y - bw;
    pix_w = w + (bw << 1);
    pix_h = h + (bw << 1);
    if (pix_w != pOld.drawable.width || pix_h != pOld.drawable.height) {
        pNew = compNewPixmap(pWin, pix_x, pix_y, pix_w, pix_h);
        if (!pNew)
            return False;
        cw.pOldPixmap = pOld;
        compSetPixmap(pWin, pNew, bw);
    }
    else {
        pNew = pOld;
        cw.pOldPixmap = null;
    }
    pNew.screen_x = cast(short)pix_x;
    pNew.screen_y = cast(short)pix_y;
    return True;
}
