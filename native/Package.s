// The compiler includes the checked signature in the symbol. Only these
// exact UI declarations can link. An undeclared external stays unresolved.
.text
.p2align 2
vx_native_rsuu_uiOpen: b _VUIBridge_uiOpen
vx_native_u_uiWidth: b _VUIBridge_uiWidth
vx_native_u_uiHeight: b _VUIBridge_uiHeight
vx_native_vu_uiTheme: b _VUIBridge_uiTheme
vx_native_vs_uiFocus: b _VUIBridge_uiFocus
vx_native_vsu_uiAfter: b _VUIBridge_uiAfter
vx_native_v_uiFullscreen: b _VUIBridge_uiFullscreen
vx_native_v_uiQuit: b _VUIBridge_uiQuit
vx_native_v_uiLayoutStart: b _VUIBridge_uiLayoutStart
vx_native_rsssssuuuuussssss_uiStage: b _VUIBridge_uiStage
vx_native_r_uiCommit: b _VUIBridge_uiCommit
vx_native_uus_uiLineAdd: b _vx_ext_uiLineAdd
vx_native_u_uiNanoseconds: b _VUIBridge_uiNanoseconds
vx_native_u_uiThreadNanoseconds: b _VUIBridge_uiThreadNanoseconds
vx_native_vu_uiBegin: b _VUIBridge_uiBegin
vx_native_usssu_uiLabelWidth: b _VUIBridge_uiLabelWidth
vx_native_rsssssuuuuussssss_uiMount: b _VUIBridge_uiMount
vx_native_c_uiWait: b _VUIBridge_uiWait
vx_native_r_uiKey: b _VUIBridge_uiKey
vx_native_r_uiValue: b _VUIBridge_uiValue
vx_native_v_uiPresent: b _VUIBridge_uiPresent
vx_native_u_uiClock: b _VUIBridge_uiClock
vx_native_u_uiReduced: b _VUIBridge_uiReduced
vx_native_rssuuu_uiCreate: b _VUIBridge_uiCreate
vx_native_rsss_uiService: b _VUIBridge_uiService
vx_native_rsuub_uiUpload:
    ldur x4, [x3, #-8]
    b _VUIBridge_uiUpload
.globl _VUIManagedText
_VUIManagedText:
    mov x2, x1
    mov x1, x0
    b .Kstring
vx_native_uuuu_uiTarget: b _vx_ext_uiTarget
vx_native_uuuuuuu_uiSolid: b _vx_ext_uiSolid
vx_native_uu_uiRender: b _vx_ext_uiRender
vx_native_uuuu_uiPixel: b _vx_ext_uiPixel
vx_native_uusu_uiPixels: b _vx_ext_uiPixels
vx_native_uu_uiTargetEnd: b _vx_ext_uiTargetEnd
