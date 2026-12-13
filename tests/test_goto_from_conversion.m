function test_goto_from_conversion()
%TEST_GOTO_FROM_CONVERSION R2023b regression for Goto/From -> lines.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_gf_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/I'],'Position',[20 100 50 114]);
add_block('built-in/Gain',[mdl '/G'],'Position',[100 95 160 135]);
add_block('built-in/Outport',[mdl '/O1'],'Position',[520 80 550 94]);
add_block('built-in/Goto',[mdl '/GotoA'],'Position',[280 100 320 130],'GotoTag','a');
add_block('built-in/From',[mdl '/FromA'],'Position',[280 200 320 230],'GotoTag','a');
add_block('built-in/Outport',[mdl '/O2'],'Position',[520 180 550 194]);
add_block('built-in/Gain',[mdl '/K'],'Position',[420 260 480 300]);
add_block('built-in/Goto',[mdl '/GotoB'],'Position',[280 360 320 390],'GotoTag','b');
add_block('built-in/From',[mdl '/FromB'],'Position',[280 440 320 470],'GotoTag','b');
add_block('built-in/Outport',[mdl '/O3'],'Position',[520 420 550 434]);
add_block('built-in/Goto',[mdl '/GotoC'],'Position',[280 520 320 550],'GotoTag','c');
add_block('built-in/From',[mdl '/FromC'],'Position',[280 600 320 630],'GotoTag','c');
add_block('built-in/Outport',[mdl '/O4'],'Position',[520 580 550 594]);
add_block('built-in/Goto',[mdl '/GotoD'],'Position',[280 680 320 710],'GotoTag','d');
add_block('built-in/SubSystem',[mdl '/S'],'Position',[650 650 750 730]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/From',[mdl '/S/FromD'],'Position',[30 40 70 70],'GotoTag','d');
add_block('built-in/Outport',[mdl '/S/out'],'Position',[200 40 230 54]);
add_line([mdl '/S'],'FromD/1','out/1');
add_line(mdl,'I/1','G/1'); add_line(mdl,'G/1','O1/1');
add_line(mdl,'G/1','GotoA/1'); add_line(mdl,'FromA/1','O2/1'); add_line(mdl,'FromA/1','K/1');
add_line(mdl,'G/1','GotoB/1'); add_line(mdl,'FromB/1','O3/1');
add_line(mdl,'FromC/1','O4/1'); add_line(mdl,'G/1','GotoD/1');
% A same-named tag in a sibling scope is not selected.
sub=[mdl '/S'];
add_block('built-in/Constant',[sub '/PrivateSource'],'Position',[30 140 60 170]);
add_block('built-in/Goto',[sub '/PrivateGoto'],'GotoTag','a','Position',[100 140 140 170]);
add_block('built-in/From',[sub '/PrivateFrom'],'GotoTag','a','Position',[190 140 230 170]);
add_block('built-in/Terminator',[sub '/PrivateSink'],'Position',[300 145 320 165]);
add_line(sub,'PrivateSource/1','PrivateGoto/1');add_line(sub,'PrivateFrom/1','PrivateSink/1');
[sBefore,gBefore]=simunanju.layout.diagramSignature(sub);
before=simunanju.layout.diagramSignature(mdl);
pA=get_param([mdl '/GotoA'],'Position'); pFA=get_param([mdl '/FromA'],'Position');
ctx=simunanju.Context(mdl,{get_param([mdl '/GotoA'],'Handle'),get_param([mdl '/FromA'],'Handle')});
r=simunanju.ops.convertGotoFroms(ctx,ctx.Selection);
assert(any(r.convertedTags=="a"),'Tag a was not converted.');
[sAfter,gAfter]=simunanju.layout.diagramSignature(sub);
assert(isequaln(sBefore,sAfter) && isequaln(gBefore,gAfter),'Another local tag was changed.');
after=simunanju.layout.diagramSignature(mdl);
assert(getSimulinkBlockHandle([mdl '/GotoA'])==-1,'GotoA still exists.');
assert(getSimulinkBlockHandle([mdl '/FromA'])==-1,'FromA still exists.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/G']),'O2 is not fed by G after conversion.');
assert(sourceBlock([mdl '/K'])==string([mdl '/G']),'K is not fed by G after conversion.');
assert(getSimulinkBlockHandle([mdl '/GotoB'])>0,'Unselected tag b was converted.');
assert(getSimulinkBlockHandle([mdl '/S/FromD'])>0,'Cross-system From was removed.');
ctx.undoStack().undo();
assert(getSimulinkBlockHandle([mdl '/GotoA'])>0,'Undo did not restore GotoA.');
assert(getSimulinkBlockHandle([mdl '/FromA'])>0,'Undo did not restore FromA.');
assert(isequal(get_param([mdl '/GotoA'],'Position'),pA),'Undo moved GotoA.');
assert(isequal(get_param([mdl '/FromA'],'Position'),pFA),'Undo moved FromA.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/FromA']),'Undo did not reconnect O2 to FromA.');
assert(sourceBlock([mdl '/K'])==string([mdl '/FromA']),'Undo did not reconnect K to FromA.');
assert(get_param(get_param([mdl '/GotoA'],'PortHandles').Inport(1),'Line')>0, ...
    'Undo did not reconnect GotoA input.');
assert(isequaln(before,simunanju.layout.diagramSignature(mdl)),'Undo changed an endpoint or signal property.');
ctx.undoStack().redo();
assert(isequaln(after,simunanju.layout.diagramSignature(mdl)),'Redo changed an endpoint or signal property.');
assert(getSimulinkBlockHandle([mdl '/GotoA'])==-1,'Redo left GotoA.');
assert(sourceBlock([mdl '/O2'])==string([mdl '/G']),'Redo did not reconnect O2 to G.');
ctx.undoStack().undo();
% No selection: convert every resolvable tag in this system and report the rest.
ctx2=simunanju.Context(mdl,{});
r2=simunanju.ops.convertGotoFroms(ctx2,{});
assert(any(r2.convertedTags=="b"),'No-selection conversion missed tag b.');
assert(getSimulinkBlockHandle([mdl '/GotoB'])==-1,'Tag b was not removed.');
assert(getSimulinkBlockHandle([mdl '/GotoC'])>0,'Unresolvable tag c was removed.');
assert(getSimulinkBlockHandle([mdl '/S/FromD'])>0,'Cross-system tag d was removed.');
assert(any(contains(r2.skipped,"c")),'Tag c was not reported as skipped.');
assert(any(contains(r2.skipped,"d")),'Tag d was not reported as skipped.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="convertGotoFroms"),'ConvertGotoFroms is missing from the registry.');
fprintf('test_goto_from_conversion: all assertions passed\n');
end

function b=sourceBlock(blockPath)
p=get_param(blockPath,'PortHandles');
l=get_param(p.Inport(1),'Line');
if l<=0, b=""; return; end
r=l; q=get_param(r,'LineParent');
while q>0, r=q; q=get_param(r,'LineParent'); end
sp=get_param(r,'SrcPortHandle');
if isscalar(sp)&&sp>0, b=string(get_param(sp,'Parent')); else, b=""; end
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
