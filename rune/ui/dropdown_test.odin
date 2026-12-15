package ui

import "core:math"
import "core:testing"
import clay "../../third_party/clay/clay-odin"
import rl "vendor:raylib"

Dropdown_Test_Options :: []string{"First","Second","Third","Fourth","Fifth","Sixth","Seventh","Eighth"}

dropdown_test_measure :: proc(text:string,size,spacing:f32) -> [2]f32 {return {f32(len(text))*size*0.5,size}}

dropdown_test_layout :: proc(ctx:^Context,state:^Dropdown,selection:^int,controls:Inputs={},options:[]string=Dropdown_Test_Options,enabled:bool=true,
	size:[2]f32={400,400},top:f32=20,nested:bool=false,icons:[]rl.Texture2D=nil,align_left:bool=false) -> (changed,action:bool) {
	assert(begin(ctx,size,controls,1.0/60))
	panel(ctx,"root",{layout={sizing={width=grow({}),height=grow({})},layoutDirection=.TopToBottom,padding=padding(20),childGap=8}})
	panel(ctx,"spacer",{layout={sizing={width=grow({}),height=fixed(top)}}});end_panel(ctx)
	if nested {scroll_panel(ctx,"outer",{layout={sizing={width=grow({}),height=fixed(80)},layoutDirection=.TopToBottom,childGap=8}},false,true)}
	changed=dropdown(ctx,"choice",state,selection,options,enabled,120,icons=icons,icon_size={16,16},align_left=align_left)
	action=button(ctx,"action","Action")
	if nested {end_panel(ctx)}
	panel(ctx,"footer_spacer",{layout={sizing={width=grow({}),height=fixed(100)}}});end_panel(ctx)
	action=button(ctx,"footer_action","Footer action") || action
	end_panel(ctx)
	assert(finish(ctx))
	return
}

dropdown_test_click :: proc(ctx:^Context,state:^Dropdown,selection:^int,id:string) -> (changed,action:bool) {
	box,found:=bounds(ctx,id);assert(found)
	point:=[2]f32{box.x+box.width*0.5,box.y+box.height*0.5}
	dropdown_test_layout(ctx,state,selection,{pointer=point,pointer_down=true})
	return dropdown_test_layout(ctx,state,selection,{pointer=point})
}

@(test)
dropdown_pointer_selection_floats_without_moving_actions :: proc(t:^testing.T) {
	ctx:Context;testing.expect(t,init(&ctx,measure=dropdown_test_measure));defer destroy(&ctx)
	ctx.style.height=30
	state:Dropdown;selection:=0
	dropdown_test_layout(&ctx,&state,&selection)
	action_before,_:=bounds(&ctx,"action")
	changed,action:=dropdown_test_click(&ctx,&state,&selection,"choice")
	testing.expect(t,state.open && !changed && !action)
	action_after,_:=bounds(&ctx,"action")
	trigger,trigger_found:=bounds(&ctx,"choice");popup,popup_found:=bounds(&ctx,"choice_popup")
	testing.expect(t,trigger_found && popup_found && action_after==action_before,"A floating list leaves surrounding menu actions in place")
	testing.expect(t,math.abs(popup.width-trigger.width)<0.01 && math.abs(popup.y-trigger.y-trigger.height-4)<0.01,"The popup matches and anchors below its trigger")
	changed,action=dropdown_test_click(&ctx,&state,&selection,"choice_option_1")
	testing.expect(t,changed && selection==1 && !state.open && !action,"Selecting an overlapping option closes the popup and never activates the covered action")
	testing.expect(t,focused(&ctx,"choice"),"Selection returns focus to the trigger")
	dropdown_test_layout(&ctx,&state,&selection)
	dropdown_test_click(&ctx,&state,&selection,"choice")
	changed,action=dropdown_test_click(&ctx,&state,&selection,"choice_option_1")
	testing.expect(t,!changed && !state.open && !action,"Selecting the current value closes without reporting a change")
}

@(test)
dropdown_visible_selection_keeps_rows_in_place_while_opening :: proc(t:^testing.T) {
	ctx:Context
	if !testing.expect(t,init(&ctx,measure=dropdown_test_measure)) {return}
	defer destroy(&ctx)
	ctx.style.height=30
	state:Dropdown;selection:=1
	options:=[]string{"First","Second","Third"}
	dropdown_test_layout(&ctx,&state,&selection,options=options)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},options=options)
	first,found:=bounds(&ctx,"choice_option_0")
	if !testing.expect(t,state.open && found) {return}
	dropdown_test_layout(&ctx,&state,&selection,options=options)
	row,_:=bounds(&ctx,"choice_option_0")
	testing.expect(t,row==first,"Revealing a visible selection must keep the first row under the pointer")
	point:=[2]f32{first.x+first.width*0.5,first.y+first.height*0.5}
	dropdown_test_layout(&ctx,&state,&selection,{pointer=point,pointer_down=true},options=options)
	changed,_:=dropdown_test_layout(&ctx,&state,&selection,{pointer=point},options=options)
	testing.expect(t,changed && !state.open && selection==0)
}

@(test)
dropdown_wheel_scroll_takes_precedence_over_opening_selection :: proc(t:^testing.T) {
	ctx:Context
	if !testing.expect(t,init(&ctx,measure=dropdown_test_measure)) {return}
	defer destroy(&ctx)
	ctx.style.height=30
	state:Dropdown;selection:=1
	dropdown_test_layout(&ctx,&state,&selection)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	viewport,found:=bounds(&ctx,"choice_options")
	if !testing.expect(t,state.open && found) {return}
	// Wheel over the gap between options on the first frame after opening.
	point:=[2]f32{viewport.x+viewport.width*0.5,viewport.y+36}
	dropdown_test_layout(&ctx,&state,&selection,{pointer=point,scroll={0,-10}})
	row,_:=bounds(&ctx,"choice_option_7")
	testing.expect(t,row.y+row.height<=viewport.y+viewport.height && selection==1)
}

@(test)
dropdown_nested_scroll_popup_draws_and_selects_beyond_parent_clip :: proc(t:^testing.T) {
	ctx:Context;testing.expect(t,init(&ctx,measure=dropdown_test_measure));defer destroy(&ctx)
	ctx.style.height=30
	state:Dropdown;selection:=0
	dropdown_test_layout(&ctx,&state,&selection,nested=true)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},nested=true)
	dropdown_test_layout(&ctx,&state,&selection,nested=true)
	outer,outer_found:=bounds(&ctx,"outer");row,row_found:=bounds(&ctx,"choice_option_2")
	testing.expect(t,outer_found && row_found && row.y>outer.y+outer.height,"The test option lies outside the enclosing menu scroll viewport")
	clips:[16]rl.Rectangle;depth:=0;rendered:=false
	for command in ctx.commands.internalArray[:ctx.commands.length] {
		b:=command.boundingBox;box:=rl.Rectangle{b.x,b.y,b.width,b.height}
		if command.commandType==.ScissorStart {
			if depth>0 {box=intersect(box,clips[depth-1])}
			clips[depth]=box;depth+=1
		} else if command.commandType==.ScissorEnd {depth-=1}
		else if command.commandType==.Rectangle && command.id==clay.ID("choice_option_2").id {
			rendered=true
			testing.expect(t,depth>0 && clips[depth-1].y+clips[depth-1].height>=row.y+row.height,"Floating popup rendering uses its own viewport instead of inheriting the menu clip")
		}
	}
	testing.expect(t,rendered && depth==0)
	point:=[2]f32{row.x+row.width*0.5,row.y+row.height*0.5}
	dropdown_test_layout(&ctx,&state,&selection,{pointer=point,pointer_down=true},nested=true)
	changed,action:=dropdown_test_layout(&ctx,&state,&selection,{pointer=point},nested=true)
	testing.expect(t,changed && selection==2 && !state.open && !action,"A visible popup option remains clickable outside its original parent clip")
}

@(test)
dropdown_icons_follow_selection_and_share_option_input :: proc(t:^testing.T) {
	ctx:Context
	if !testing.expect(t,init(&ctx,measure=dropdown_test_measure)) {return}
	defer destroy(&ctx)
	ctx.style.height=38
	state:Dropdown;selection:=0
	icons:=[]rl.Texture2D{{id=1,width=24,height=24},{id=2,width=24,height=24}}
	dropdown_test_layout(&ctx,&state,&selection,icons=icons)
	testing.expect(t,len(ctx.previous_widgets)==3 && focused(&ctx,"choice"),"An icon adds no focus stop")
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},icons=icons)
	dropdown_test_layout(&ctx,&state,&selection,icons=icons)
	trigger,trigger_found:=bounds(&ctx,"choice")
	row,row_found:=bounds(&ctx,"choice_option_1")
	if !testing.expect(t,state.open && trigger_found && row_found) {return}
	trigger_icon,option_icon:clay.BoundingBox
	image_count:=0
	for command in ctx.commands.internalArray[:ctx.commands.length] {
		if command.commandType!=.Image {continue}
		image_count+=1
		box:=command.boundingBox
		texture:=cast(^rl.Texture2D)command.renderData.image.imageData
		if texture.id==1 && box.y>=trigger.y && box.y+box.height<=trigger.y+trigger.height {trigger_icon=box}
		if texture.id==2 && box.y>=row.y && box.y+box.height<=row.y+row.height {option_icon=box}
	}
	if !testing.expect(t,image_count==3 && trigger_icon.width==16 && option_icon.width==16,
		"The trigger and two matching rows have icons, and remaining rows display text") {return}
	point:=[2]f32{option_icon.x+8,option_icon.y+8}
	dropdown_test_layout(&ctx,&state,&selection,{pointer=point,pointer_down=true},icons=icons)
	changed,action:=dropdown_test_layout(&ctx,&state,&selection,{pointer=point},icons=icons)
	testing.expect(t,changed && selection==1 && !state.open && !action && focused(&ctx,"choice"),"Selecting the image chooses its option")
	dropdown_test_layout(&ctx,&state,&selection,{pointer=point},icons=icons)
	image_count=0
	for command in ctx.commands.internalArray[:ctx.commands.length] {
		if command.commandType!=.Image {continue}
		image_count+=1
		texture:=cast(^rl.Texture2D)command.renderData.image.imageData
		testing.expect(t,texture.id==2,"The closed trigger shows the newly equipped icon")
	}
	testing.expect(t,image_count==1)
	selection=-1
	dropdown_test_layout(&ctx,&state,&selection,icons=icons)
	for command in ctx.commands.internalArray[:ctx.commands.length] {
		testing.expect(t,command.commandType!=.Image,"An invalid selection has no trigger icon")
	}
}

@(test)
dropdown_left_aligned_icons_and_labels_share_columns :: proc(t:^testing.T) {
	ctx:Context
	if !testing.expect(t,init(&ctx,measure=dropdown_test_measure)) {return}
	defer destroy(&ctx)
	ctx.style.height=32
	state:Dropdown;selection:=0
	options:=[]string{"First","Longest","Empty"}
	icons:=[]rl.Texture2D{{id=1,width=24,height=24},{id=2,width=24,height=24}}
	dropdown_test_layout(&ctx,&state,&selection,options=options,icons=icons,align_left=true)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},options=options,icons=icons,align_left=true)
	dropdown_test_layout(&ctx,&state,&selection,options=options,icons=icons,align_left=true)
	trigger,found:=bounds(&ctx,"choice")
	if !testing.expect(t,found && state.open) {return}
	icon_x:=trigger.x+BUTTON_PADDING
	label_x:=icon_x+16+6
	icon_count,label_count:=0,0
	last_icon:clay.BoundingBox
	for command in ctx.commands.internalArray[:ctx.commands.length] {
		box:=command.boundingBox
		#partial switch command.commandType {
		case .Image:
			icon_count+=1
			testing.expect(t,math.abs(box.x-icon_x)<0.01,"Trigger and row icons share the same left edge")
			texture:=cast(^rl.Texture2D)command.renderData.image.imageData
			if texture.id==2 {last_icon=box}
		case .Text:
			value:=command.renderData.text.stringContents
			name:=string(value.chars[:value.length])
			if name!="Empty" && name!="First" && name!="Longest" && box.y>=trigger.y+trigger.height {continue}
			label_count+=1
			testing.expect(t,math.abs(box.x-label_x)<0.01,"Labels align even when an option has no image")
		}
	}
	if !testing.expect(t,icon_count==3 && label_count==4 && last_icon.width==16) {return}
	point:=[2]f32{last_icon.x+8,last_icon.y+8}
	viewport,viewport_found:=bounds(&ctx,"choice_options")
	clip:=clay.BoundingBox{viewport.x,viewport.y,viewport.width,viewport.height}
	if !testing.expect(t,viewport_found && scroll_contains(clip,point),"The pointer lands on an icon inside the popup's viewport") {return}
	dropdown_test_layout(&ctx,&state,&selection,{pointer=point,pointer_down=true},options=options,icons=icons,align_left=true)
	changed,action:=dropdown_test_layout(&ctx,&state,&selection,{pointer=point},options=options,icons=icons,align_left=true)
	testing.expect(t,changed && selection==1 && !state.open && !action && focused(&ctx,"choice"),"Clicking the aligned icon selects its row")
}

@(test)
dropdown_keyboard_wrap_reveals_options_and_cancel_keeps_selection :: proc(t:^testing.T) {
	ctx:Context;testing.expect(t,init(&ctx,measure=dropdown_test_measure));defer destroy(&ctx)
	ctx.style.height=30
	state:Dropdown;selection:=0
	dropdown_test_layout(&ctx,&state,&selection)
	changed,action:=dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	testing.expect(t,state.open && !changed && !action,"Accept opens without immediately choosing a row")
	dropdown_test_layout(&ctx,&state,&selection,{previous=true})
	testing.expect(t,state.highlighted==7 && selection==0,"Up wraps within the popup without changing the committed value")
	dropdown_test_layout(&ctx,&state,&selection)
	viewport,found:=bounds(&ctx,"choice_options");row,row_found:=bounds(&ctx,"choice_option_7")
	testing.expect(t,found && row_found && row.y>=viewport.y && row.y+row.height<=viewport.y+viewport.height+0.01,"Keyboard navigation reveals an initially hidden option")
	changed,action=dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	testing.expect(t,changed && selection==7 && !state.open && !action,"Accept commits only the highlighted row")
	dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	dropdown_test_layout(&ctx,&state,&selection,{next=true})
	testing.expect(t,state.open && state.highlighted==0)
	changed,action=dropdown_test_layout(&ctx,&state,&selection,{cancel=true,activate=true})
	testing.expect(t,!state.open && selection==7 && !changed && !action,"Cancel wins over simultaneous accept and preserves the selected option")
}

@(test)
dropdown_outside_press_is_consumed_and_blocking_retains_state :: proc(t:^testing.T) {
	ctx:Context;testing.expect(t,init(&ctx,measure=dropdown_test_measure));defer destroy(&ctx)
	ctx.style.height=30
	state:Dropdown;selection:=0
	dropdown_test_layout(&ctx,&state,&selection)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	dropdown_test_layout(&ctx,&state,&selection,{blocked=true,cancel=true,next=true,activate=true})
	testing.expect(t,state.open && state.highlighted==0 && selection==0,"Console blocking leaves the choice untouched")
	footer,found:=bounds(&ctx,"footer_action");testing.expect(t,found)
	point:=[2]f32{footer.x+footer.width*0.5,footer.y+footer.height*0.5}
	changed,action:=dropdown_test_layout(&ctx,&state,&selection,{pointer=point,pointer_down=true})
	testing.expect(t,!state.open && !changed && !action,"An outside press closes without changing selection")
	_,action=dropdown_test_layout(&ctx,&state,&selection,{pointer=point})
	testing.expect(t,!action,"The outside release cannot leak to a menu action")
	_,action=dropdown_test_click(&ctx,&state,&selection,"footer_action")
	testing.expect(t,action,"The menu accepts a fresh click after dismissal")
}

@(test)
dropdown_empty_disabled_invalid_indices_and_small_windows_are_safe :: proc(t:^testing.T) {
	ctx:Context;testing.expect(t,init(&ctx,measure=dropdown_test_measure));defer destroy(&ctx)
	ctx.style.height=30
	state:=Dropdown{open=true};selection:=-1
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},options={})
	testing.expect(t,!state.open && selection==-1)
	state.open=true
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},enabled=false)
	testing.expect(t,!state.open && selection==-1)
	dropdown_test_layout(&ctx,&state,&selection)
	reset_focus(&ctx)
	dropdown_test_layout(&ctx,&state,&selection)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	testing.expect(t,state.open && state.highlighted==0 && selection==-1,"Invalid selection is not rewritten until the user chooses")
	dropdown_test_layout(&ctx,&state,&selection,{activate=true})
	testing.expect(t,!state.open && selection==0)
	dropdown_test_layout(&ctx,&state,&selection,size={400,160},top=70)
	dropdown_test_layout(&ctx,&state,&selection,{activate=true},size={400,160},top=70)
	popup,found:=bounds(&ctx,"choice_popup")
	testing.expect(t,found && popup.y>=0 && popup.y+popup.height<=160,"A popup near the bottom opens above and remains inside the window")
}
