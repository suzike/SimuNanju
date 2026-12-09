function test_analysis_and_straighten()
%TEST_ANALYSIS_AND_STRAIGHTEN R2023b regression for analysis actions and straighten.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ana_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl));
% Top level: TI -> S -> TO, plus a separate Goto/From pair.
add_block('built-in/Inport',[mdl '/TI'],'Position',[20 100 50 114]);
add_block('built-in/SubSystem',[mdl '/S'],'Position',[120 80 220 140]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/i'],'Position',[20 20 50 34]);
add_block('built-in/Gain',[mdl '/S/g'],'Position',[100 15 150 40]);
add_block('built-in/Outport',[mdl '/S/o'],'Position',[200 20 230 34]);
add_line([mdl '/S'],'i/1','g/1'); add_line([mdl '/S'],'g/1','o/1');
add_block('built-in/Outport',[mdl '/TO'],'Position',[320 100 350 114]);
add_line(mdl,'TI/1','S/1'); add_line(mdl,'S/1','TO/1');
add_block('built-in/Constant',[mdl '/CG'],'Position',[20 260 70 280]);
add_block('built-in/Goto',[mdl '/G'],'Position',[120 260 160 280]);
add_block('built-in/From',[mdl '/F'],'Position',[220 260 260 280]);
add_block('built-in/Gain',[mdl '/FG'],'Position',[300 255 350 285]);
add_line(mdl,'CG/1','G/1'); add_line(mdl,'F/1','FG/1');
set_param([mdl '/G'],'GotoTag','tagA'); set_param([mdl '/F'],'GotoTag','tagA');
% Straighten fixture: A -> B with B offset vertically.
add_block('built-in/Inport',[mdl '/AI'],'Position',[20 400 50 414]);
add_block('built-in/Gain',[mdl '/A'],'Position',[100 400 160 440]);
add_block('built-in/Gain',[mdl '/B'],'Position',[260 500 320 540]);
add_block('built-in/Outport',[mdl '/BO'],'Position',[420 500 450 514]);
add_line(mdl,'AI/1','A/1'); add_line(mdl,'A/1','B/1'); add_line(mdl,'B/1','BO/1');
set_param([mdl '/A'],'Position',[100 400 160 440]);
set_param([mdl '/B'],'Position',[260 500 320 540]);
% --- traversal
[b,~]=simunanju.analysis.upstreamBlocks(get_param([mdl '/S/g'],'Handle'));
assert(any(strcmp(b,[mdl '/TI'])),'Upstream did not cross the subsystem boundary.');
assert(any(strcmp(b,[mdl '/S/i'])),'The inner Inport is not part of the upstream trace.');
[d,~]=simunanju.analysis.downstreamBlocks(get_param([mdl '/S/g'],'Handle'));
assert(any(strcmp(d,[mdl '/TO'])),'Downstream did not cross the subsystem boundary.');
[b2,~]=simunanju.analysis.upstreamBlocks(get_param([mdl '/FG'],'Handle'));
assert(any(strcmp(b2,[mdl '/CG']))&&any(strcmp(b2,[mdl '/G'])),'Goto/From upstream trace is incomplete.');
[d2,~]=simunanju.analysis.downstreamBlocks(get_param([mdl '/CG'],'Handle'));
assert(any(strcmp(d2,[mdl '/FG'])),'Goto/From downstream trace is incomplete.');
% --- name search and highlights
lineA=get_param(get_param([mdl '/A'],'PortHandles').Outport(1),'Line'); set_param(lineA,'Name','sig_alpha');
rows=simunanju.analysis.findSignalsByName(mdl,'SIG_');
assert(~isempty(rows)&&any(strcmp([rows.label],"sig_alpha")),'Name search missed the labelled signal.');
simunanju.analysis.clearHighlights(mdl);
simunanju.analysis.highlightFound(get_param([mdl '/A'],'Handle'));
assert(contains(string(get_param([mdl '/A'],'HiliteAncestors')),'find'),'Highlight was not applied.');
simunanju.analysis.clearHighlights(mdl);
% --- straighten: forward alignment, undo, redo, collision
ctx=simunanju.Context(mdl,{get_param([mdl '/A'],'Handle')});
report=simunanju.ops.straightenLines(ctx,{get_param([mdl '/A'],'Handle')}, ...
    struct('Direction',"forward",'Recursive',false,'MaxShift',200,'Route',false));
assert(any(report.moved==string([mdl '/B'])),'Forward straighten did not move the destination.');
aOut=get_param(get_param([mdl '/A'],'PortHandles').Outport(1),'Position');
bIn=get_param(get_param([mdl '/B'],'PortHandles').Inport(1),'Position');
assert(abs(aOut(2)-bIn(2))<=1,'Ports are not level after straighten.');
bAfter=get_param([mdl '/B'],'Position'); assert(bAfter(1)==260&&bAfter(3)==320,'X or width changed.');
st=ctx.undoStack(); st.undo();
assert(isequal(get_param([mdl '/B'],'Position'),[260 500 320 540]),'Undo did not restore the block.');
st.redo();
assert(isequal(get_param([mdl '/B'],'Position'),bAfter),'Redo did not reapply the alignment.');
st.undo();
add_block('built-in/Gain',[mdl '/C'],'Position',[260 400 320 440]);
ctx2=simunanju.Context(mdl,{get_param([mdl '/A'],'Handle')});
r2=simunanju.ops.straightenLines(ctx2,{get_param([mdl '/A'],'Handle')}, ...
    struct('Direction',"forward",'Recursive',false,'MaxShift',200,'Route',false));
assert(r2.skipped>=1&&isequal(get_param([mdl '/B'],'Position'),[260 500 320 540]),'Collision was not refused.');
% --- registry/menu discovery
list=simunanju.actions.registry(); ids=arrayfun(@(a) string(a.id()),list);
need=["straightenLines","highlightSources","jumpDestinations","jumpSource","findSignalByName","clearHighlights"];
assert(all(ismember(need,ids)),'New actions are missing from the registry.');
set_param([mdl '/A'],'Selected','on');
simunanju.dispatch('highlightSources',mdl);
assert(contains(string(get_param([mdl '/AI'],'HiliteAncestors')),'find'),'Menu dispatch did not highlight the source.');
simunanju.dispatch('clearHighlights',mdl);
fprintf('test_analysis_and_straighten: all assertions passed\n');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
