function test_adjust_and_reports()
%TEST_ADJUST_AND_REPORTS R2023b regression for port-row alignment and PDF reports.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ar_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
tmp=tempname; mkdir(tmp); folderCleanup=onCleanup(@() rmdir(tmp,'s')); %#ok<NASGU>
% Subsystem with two outputs feeding destinations at y=100 and y=300.
add_block('built-in/SubSystem',[mdl '/S'],'Position',[100 300 200 340]);
lines=find_system([mdl '/S'],'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for b={'In1','Out1'}
    p=[mdl '/S/' b{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[mdl '/S/i'],'Position',[20 60 50 74]);
add_block('built-in/Gain',[mdl '/S/g'],'Position',[100 55 150 79]);
add_block('built-in/Outport',[mdl '/S/o1'],'Position',[210 20 240 34]);
add_block('built-in/Outport',[mdl '/S/o2'],'Position',[210 100 240 114]);
add_line([mdl '/S'],'i/1','g/1'); add_line([mdl '/S'],'g/1','o1/1'); add_line([mdl '/S'],'g/1','o2/1');
add_block('built-in/Gain',[mdl '/D1'],'Position',[350 80 410 120]);
add_block('built-in/Gain',[mdl '/D2'],'Position',[350 280 410 320]);
add_line(mdl,'S/1','D1/1'); add_line(mdl,'S/2','D2/1');
ctx=simunanju.Context(mdl,{get_param([mdl '/S'],'Handle')});
before=get_param([mdl '/S'],'Position');
r=simunanju.ops.alignBlocksToPorts(ctx,{get_param([mdl '/S'],'Handle')},"destinations",struct('Pad',10,'AllowResize',true));
assert(any(r.moved==string([mdl '/S'])),'Destination alignment did not move the subsystem.');
p=get_param([mdl '/S'],'Position'); c=(p(2)+p(4))/2;
assert(abs(c-200)<=1,'Subsystem centre is not on the destination port row.');
assert(p(4)-p(2)>=200,'Resizable subsystem did not cover the port range.');
st=ctx.undoStack(); st.undo(); assert(isequal(get_param([mdl '/S'],'Position'),before),'Undo did not restore the subsystem.');
st.redo(); assert(isequal(get_param([mdl '/S'],'Position'),p),'Redo did not reapply the alignment.');
st.undo();
% Sources: a Sum fed from two rows must centre (and grow) on the source rows.
add_block('built-in/Inport',[mdl '/IA'],'Position',[20 93 50 107]);
add_block('built-in/Inport',[mdl '/IB'],'Position',[20 293 50 307]);
add_block('built-in/Sum',[mdl '/SUM'],'Position',[300 300 340 360]);
add_line(mdl,'IA/1','SUM/1'); add_line(mdl,'IB/1','SUM/2');
ctx2=simunanju.Context(mdl,{get_param([mdl '/SUM'],'Handle')});
sumBefore=get_param([mdl '/SUM'],'Position');
r2=simunanju.ops.alignBlocksToPorts(ctx2,{get_param([mdl '/SUM'],'Handle')},"sources",struct('Pad',10,'AllowResize',true));
assert(any(r2.moved==string([mdl '/SUM'])),'Source alignment did not move the Sum block.');
ps=get_param([mdl '/SUM'],'Position'); cs=(ps(2)+ps(4))/2;
assert(abs(cs-200)<=1,'Sum centre is not on the source port row.');
assert(ps(4)-ps(2)>=200,'Sum did not grow to cover the source rows.');
ctx2.undoStack().undo(); assert(isequal(get_param([mdl '/SUM'],'Position'),sumBefore),'Sum undo failed.');
ctx2.undoStack().redo();
% Reports are read-only and non-empty.
sig0=simunanju.layout.diagramSignature(mdl);
f1=fullfile(tmp,'signature.pdf'); f2=fullfile(tmp,'relationship.pdf');
simunanju.analysis.subsystemSignatureReport([mdl '/S'],string(f1));
simunanju.analysis.effectiveRelationshipReport([mdl '/S'],string(f2));
d1=dir(f1); d2=dir(f2);
assert(~isempty(d1)&&d1.bytes>1000,'Signature PDF is missing or empty.');
assert(~isempty(d2)&&d2.bytes>1000,'Relationship PDF is missing or empty.');
assert(isequaln(sig0,simunanju.layout.diagramSignature(mdl)),'Report generation changed the model.');
% Registry entries
clear simunanju.actions.registry
list=simunanju.actions.registry(); ids=arrayfun(@(a) string(a.id()),list);
need=["adjustToDestinations","adjustToSources","generateSignaturePdf","effectiveRelationshipPdf"];
assert(all(ismember(need,ids)),'Adjust/report actions are missing from the registry.');
fprintf('test_adjust_and_reports: all assertions passed\n');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
