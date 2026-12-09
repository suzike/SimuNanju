function test_match_block_size()
%TEST_MATCH_BLOCK_SIZE R2023b regression for icon-text block sizing.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ms_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Constant',[mdl '/C1'],'Position',[40 40 90 80],'Value','a_very_long_constant_value');
add_block('built-in/Constant',[mdl '/C2'],'Position',[40 120 90 160],'Value','1');
add_block('built-in/Goto',[mdl '/G'],'Position',[200 40 240 70],'GotoTag','LongGotoTagName');
add_block('built-in/From',[mdl '/F'],'Position',[200 120 240 150],'GotoTag','LongGotoTagName');
add_block('built-in/Gain',[mdl '/K'],'Position',[300 40 360 80]);
add_block('built-in/Gain',[mdl '/K2'],'Position',[300 200 360 240]);
add_block('built-in/Trigonometry',[mdl '/T'],'Position',[300 120 340 160],'Operator','sin');
add_line(mdl,'C1/1','G/1'); add_line(mdl,'C2/1','K/1'); add_line(mdl,'F/1','K2/1');
pC1=get_param([mdl '/C1'],'Position'); pC2=get_param([mdl '/C2'],'Position');
pG=get_param([mdl '/G'],'Position'); pK=get_param([mdl '/K'],'Position');
sel={get_param([mdl '/C1'],'Handle'),get_param([mdl '/C2'],'Handle'), ...
    get_param([mdl '/G'],'Handle'),get_param([mdl '/F'],'Handle'), ...
    get_param([mdl '/K'],'Handle'),get_param([mdl '/T'],'Handle')};
ctx=simunanju.Context(mdl,sel);
r=simunanju.ops.matchBlockSizeToIconText(ctx,sel, ...
    struct('Padding',6,'UniformByType',true,'Route',false));
assert(any(r.skipped==string([mdl '/K'])),'Unsupported Gain was not reported as skipped.');
nC1=get_param([mdl '/C1'],'Position'); nC2=get_param([mdl '/C2'],'Position');
assert(nC1(3)-nC1(1)>pC2(3)-pC2(1),'Long Constant did not grow.');
assert(isequal([nC1(3)-nC1(1),nC1(4)-nC1(2)],[nC2(3)-nC2(1),nC2(4)-nC2(2)]), ...
    'UniformByType did not give both Constants the same size.');
assert(isequal(get_param([mdl '/K'],'Position'),pK),'Unsupported Gain was resized.');
nG=get_param([mdl '/G'],'Position');
assert(nG(3)-nG(1)>pG(3)-pG(1),'Goto was not widened for its tag.');
% Centre is preserved.
assert(abs((nC1(1)+nC1(3))/2-(pC1(1)+pC1(3))/2)<=1,'Block centre moved horizontally.');
assert(abs((nC1(2)+nC1(4))/2-(pC1(2)+pC1(4))/2)<=1,'Block centre moved vertically.');
ctx.undoStack().undo();
assert(isequal(get_param([mdl '/C1'],'Position'),pC1),'Undo did not restore Constant C1.');
assert(isequal(get_param([mdl '/C2'],'Position'),pC2),'Undo did not restore Constant C2.');
assert(isequal(get_param([mdl '/G'],'Position'),pG),'Undo did not restore Goto.');
ctx.undoStack().redo();
rp=get_param([mdl '/C1'],'Position');
assert(rp(3)-rp(1)>10,'Redo did not reapply the size.');
ctx.undoStack().undo();
% Empty selection: all supported blocks in the current system.
ctx2=simunanju.Context(mdl,{});
r2=simunanju.ops.matchBlockSizeToIconText(ctx2,{}, ...
    struct('Padding',4,'UniformByType',false,'Route',false));
assert(numel(r2.resized)>=4,'Empty-selection mode did not process all supported blocks.');
assert(any(r2.skipped==string([mdl '/K'])),'Empty-selection mode did not skip Gain.');
clear simunanju.actions.registry
ids=arrayfun(@(a) string(a.id()),simunanju.actions.registry());
assert(any(ids=="matchBlockSize"),'MatchBlockSize is missing from the registry.');
fprintf('test_match_block_size: all assertions passed\n');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
