package ui

import "core:fmt"
import "core:math"
import clay "../../third_party/clay/clay-odin"
import rl "vendor:raylib"

// Caller-owned interaction state. Options and the selected index stay with the
// caller; no strings or heap allocations are retained by this control.
Dropdown :: struct {
	open: bool,
	highlighted: int,
	pointer: [2]f32,
	pointer_down: bool,
	reveal: bool,
}

@(private)
DROPDOWN_OPTION_PADDING :: 4

// A zero-based selection. Invalid indices display a prompt until an option is
// chosen. Declare before other controls in the same menu so the open popup can
// consume their keyboard input. The floating list does not affect menu layout.
// Optional icons correspond to option indices and remain borrowed through draw.
// Left alignment gives the trigger and popup a common label and icon column.
dropdown :: proc(ctx:^Context,id:string,state:^Dropdown,selected:^int,options:[]string,
	enabled:bool=true,height:f32=240,icons:[]rl.Texture2D=nil,icon_size:[2]f32={},align_left:bool=false) -> bool {
	assert(ctx.building)
	usable:=enabled && state!=nil && selected!=nil && len(options)>0
	reserve_icon:=align_left && len(icons)>0
	text:="No options" if len(options)==0 else "Select..."
	selected_icon:rl.Texture2D
	if selected!=nil && selected^>=0 && selected^<len(options) {
		text=options[selected^]
		if selected^<len(icons) {selected_icon=icons[selected^]}
	}
	if !usable {
		if state!=nil {state.open=false;state.reveal=false;state.pointer=ctx.inputs.pointer;state.pointer_down=ctx.inputs.pointer_down}
		button_with_layout(ctx,id,text,false,selected_icon,icon_size,align_left=align_left,reserve_icon=reserve_icon)
		return false
	}
	controls:=ctx.inputs
	key:=clay.ID(id).id
	was_open:=state.open
	if was_open && !controls.blocked {
		if controls.cancel || (controls.pointer_down && !state.pointer_down &&
			!clay.PointerOver({id=key}) && !clay.PointerOver(clay.ID(fmt.tprintf("%s_popup",id)))) {
			state.open=false;state.reveal=false
			ctx.active_id,ctx.clicked_id,ctx.focus_id=0,0,key
			ctx.inputs.activate=false
		}
	}
	if state.open {ctx.inputs.activate=false}
	if button_with_layout(ctx,id,fmt.tprintf("%s  %s",text,"^" if state.open else "v"),true,selected_icon,icon_size,
		align_left=align_left,reserve_icon=reserve_icon) && !controls.blocked {
		state.open=!state.open
		ctx.inputs.activate=false
		if state.open {
			state.highlighted=selected^ if selected^>=0 && selected^<len(options) else 0
			state.reveal=true
		}
	}
	changed:=false
	if state.open {
		state.highlighted=clamp(state.highlighted,0,len(options)-1)
		if was_open && !controls.blocked && controls.next!=controls.previous {
			state.highlighted=(state.highlighted+(1 if controls.next else -1)+len(options))%len(options)
			state.reveal=true
		}
		if !controls.blocked && controls.pointer!=state.pointer {
			for _,i in options {
				if ctx.hovered_id==clay.ID(fmt.tprintf("%s_option_%d",id,i)).id {state.highlighted=i;state.reveal=false;break}
			}
		}
		ctx.focus_id=clay.ID(fmt.tprintf("%s_option_%d",id,state.highlighted)).id
		// Capture pointer hits over the rest of the screen. The list is a separate
		// higher floating root, so its options and scroll gutter remain usable.
		panel(ctx,fmt.tprintf("%s_backdrop",id),{layout={sizing={width=grow({}),height=grow({})}},
			floating={attachTo=.Root,zIndex=1000,pointerCaptureMode=.Capture}})
		end_panel(ctx)
		anchor:=clay.GetElementData({id=key}).boundingBox
		root:=clay.GetElementData(clay.ID("Clay__RootContainer")).boundingBox
		limit:=height if height>0 && !math.is_inf(height) && !math.is_nan(height) else 240
		popup_height:=min(limit,f32(len(options))*(ctx.style.height+4)+2*DROPDOWN_OPTION_PADDING)
		above:=false
		if root.height>0 {
			below:=max(root.height-anchor.y-anchor.height-4,0)
			upper:=max(anchor.y-4,0)
			above=below<popup_height && upper>below
			popup_height=min(popup_height,upper if above else below)
		}
		panel(ctx,fmt.tprintf("%s_popup",id),{
			layout={sizing={width=fixed(max(anchor.width,1)),height=fixed(max(popup_height,1))}},
			floating={attachTo=.ElementWithId,parentId=key,zIndex=1001,pointerCaptureMode=.Capture,
				attachment={element=.LeftBottom if above else .LeftTop,parent=.LeftTop if above else .LeftBottom},offset={0,-4 if above else 4}},
			backgroundColor=ctx.style.surface,cornerRadius=corners(ctx.style.radius),
		})
		list_id:=fmt.tprintf("%s_options",id)
		// begin() already applied the wheel, including over gaps between rows.
		if was_open && !controls.blocked && controls.scroll[1]!=0 && clay.PointerOver(clay.ID(list_id)) {state.reveal=false}
		if state.reveal {
			data:=clay.GetScrollContainerData(clay.ID(list_id))
			if data.found && data.scrollPosition!=nil && data.scrollContainerDimensions.height>0 {
				top:=DROPDOWN_OPTION_PADDING+f32(state.highlighted)*(ctx.style.height+4)
				// Scroll offsets are negative. Keep the row between the two
				// padded edges, aligning its top if the viewport is too short.
				minimum:=DROPDOWN_OPTION_PADDING-top
				maximum:=clamp(data.scrollContainerDimensions.height-top-ctx.style.height-DROPDOWN_OPTION_PADDING,minimum,0)
				data.scrollPosition^[1]=clamp(data.scrollPosition^[1],minimum,maximum)
				state.reveal=false
			}
		}
		scroll_panel(ctx,list_id,{layout={sizing={width=grow({}),height=grow({})},layoutDirection=.TopToBottom,
			padding=padding(DROPDOWN_OPTION_PADDING),childGap=4}},false,true)
		ctx.inputs.activate=controls.activate && was_open && !controls.blocked
		// The popup inset already contributes to the rows' left padding.
		row_padding:=u16(BUTTON_PADDING-DROPDOWN_OPTION_PADDING if align_left else BUTTON_PADDING)
		for option,i in options {
			icon:=icons[i] if i<len(icons) else rl.Texture2D{}
			if button_with_layout(ctx,fmt.tprintf("%s_option_%d",id,i),option,true,icon,icon_size,
				align_left=align_left,reserve_icon=reserve_icon,padding_left=row_padding) {
				changed=selected^!=i;selected^=i;state.open=false;state.reveal=false
				ctx.focus_id=key;ctx.active_id,ctx.clicked_id=0,0;ctx.inputs.activate=false
			}
		}
		end_panel(ctx);end_panel(ctx)
	}
	state.pointer=controls.pointer
	state.pointer_down=controls.pointer_down
	if was_open || state.open {
		// Inputs are frame-local. Modal ownership ends on the next begin, and the
		// closing click/accept cannot activate an action underneath the popup.
		ctx.inputs.blocked=true
		ctx.inputs.activate,ctx.inputs.cancel,ctx.inputs.next,ctx.inputs.previous=false,false,false,false
	}
	return changed
}
