function rows=bench_complete_layout(outDir)
%BENCH_COMPLETE_LAYOUT Measure one Complete preview per frozen R2023b demo.
%   matlab -batch "addpath(pwd,'tests'); rows=bench_complete_layout(string(tempname));"
% Human is an untouched copy. The review compares the seed-7 scatter with
% the published winner. Stage and total seconds exclude export and replay.
arguments
    outDir (1,1) string = string(tempname)
end
assert(batchStartupOptionUsed,'simunanju:test:BatchRequired','Run this comparison in an isolated -batch process.');
root=fileparts(fileparts(mfilename('fullpath')));
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
base=jsondecode(fileread(fullfile(root,'tests','layout_baseline.json')));
names={base.models.model};
assert(numel(names)==11 && numel(unique(names))==11,'Expected eleven distinct baseline models.');
oldPath=path; restorePath=onCleanup(@()path(oldPath));
state=rng; restoreRng=onCleanup(@()rng(state));
addpath(root,'-begin'); addpath(demos,'-end');
if ~isfolder(outDir)
    [ok,msg,id]=mkdir(outDir); assert(ok && isempty(id),'Cannot create comparison directory: %s',msg);
end
entries=dir(outDir);
assert(all(ismember({entries.name},{'.','..'})),'Choose a new or empty comparison directory.');
[ok,attr]=fileattrib(char(outDir)); assert(ok && isscalar(attr) && attr.directory);
outDir=attr.Name; fprintf('Complete comparison: %s\n',outDir);
rows=struct([]);
for k=1:numel(names)
    name=names{k}; [~,label]=fileparts(name); src=fullfile(demos,name);
    row=struct('name',name,'human',[],'auto',[],'complete',[],'stages',[], ...
        'totalSeconds',[],'movedNotes',0,'status','failed','reason','');
    try
        original=Simulink.getFileChecksum(src);
        [plain,files]=diagnosticCopy(src,false); %#ok<ASGLU> keep the owned directory until readHuman closes its model
        human=readHuman(plain,fullfile(outDir,[label '_human.png'])); row.human=human.metrics;
        clear files
        % diagnosticCopy resets rng(7,'twister') for EACH fresh scatter.
        [file,files]=diagnosticCopy(src,true); %#ok<ASGLU> keep the owned scatter until verification finishes
        disk=Simulink.getFileChecksum(file);
        row=runComplete(row,file,human,fullfile(outDir,label));
        % The owned handles have closed; check both files before disposal.
        assert(strcmp(disk,Simulink.getFileChecksum(file)) && strcmp(original,Simulink.getFileChecksum(src)), ...
            'The saved input or shipped demo changed on disk.');
    catch err
        row.status='failed'; row.reason=err.message;
    end
    clear files
    rows=[rows;row]; %#ok<AGROW>
    if strcmp(row.status,'ok')
        fprintf('%s: crossings human %d, Auto %d, Complete %d, notes %d (%.2fs)\n', ...
            name,row.human.numCrossings,row.auto.numCrossings,row.complete.numCrossings,row.movedNotes,row.totalSeconds);
    else
        fprintf(2,'FAIL %s: %s\n',name,row.reason);
    end
end
report=fullfile(outDir,'complete_comparison.json');
f=fopen(report,'wt','n','UTF-8'); assert(f>=0,'Cannot create %s.',report);
closeFile=onCleanup(@()fclose(f)); fprintf(f,'%s\n',jsonencode(rows,'PrettyPrint',true)); clear closeFile
assert(all(strcmp({rows.status},'ok')),'One or more comparisons failed; inspect %s.',report);
end

function human=readHuman(file,image)
[scope,owner]=ownLoad(file); %#ok<ASGLU> lifetime guard
human=frame(scope);
print(['-s' scope],'-dpng','-r110',image);
end

function row=runComplete(row,file,human,review)
[scope,owner]=ownLoad(file); %#ok<ASGLU> lifetime guard
[before,baseline]=frame(scope); ids=lineIds(scope);
assert(isequaln(before.semantic,human.semantic) && isequal(before.tree,human.tree), ...
    'Scrambling changed the original semantics or line tree.');
reg=simunanju.undo.ActionStack.registry();
assert(~isKey(reg,scope),'Refusing to reuse an existing history.');
ctx=simunanju.Context(scope); st=ctx.undoStack();
history=onCleanup(@()forgetStack(scope,st));
t=tic;
try
    r=simunanju.previewLayout(scope,'Mode','complete','OutputDir',fileparts(file), ...
        'OpenPreview',false,'ForceReevaluate',true);
    row.totalSeconds=toc(t);
    row.stages=r.stages; row.movedNotes=r.movedNotes;
    for k=1:numel(row.stages),row.stages(k).metrics=summary(r.stages(k).metrics);end
    verify(scope,before,ids);
    assert(strcmp(r.scope,scope) && strcmp(r.mode,'complete') && r.accepted && ~r.cancelled && ...
        r.stability.verified && isfile(r.file),'No stable Complete output: %s',r.reason);
    assert(r.stability.allStagesVerified,'A non-skipped stage did not pass stability verification.');
    assert(isequal({r.stages.name},{'auto','joint-terminals','refine'}) && ...
        all(ismember({r.stages.status},{'accepted','retained','skipped'})) && ...
        strcmp(r.stages(1).status,'accepted'),'Missing or unaccepted Auto result, or incomplete stage sequence.');
    row.auto=summary(r.stages(1).metrics);
    [preview,view]=ownLoad(r.file); %#ok<ASGLU> release before testing writeback from disk
    assert(strcmp(preview,r.previewScope),'Wrong published diagram.');
    [goal,measured]=frame(r.previewScope);
    assert(isequaln(before.semantic,goal.semantic) && isequal(before.tree,goal.tree), ...
        'Reopened winner changed the original semantics or line tree.');
    assert(isequaln(before.metrics,summary(r.baseline)) && isequaln(goal.metrics,summary(r.metrics)) && ...
        isequaln(goal.metrics,summary(r.stages(end).metrics)),'Measured diagrams disagree with the stage report.');
    [ok,why]=simunanju.metrics.qualityGate(baseline,measured);
    assert(ok,'Reopened winner failed the input quality gate: %s',why);
    % Render both diagrams before touching the live, scrambled copy.
    page=simunanju.writeLayoutReview(r,review);
    assert(isfile(page) && isfile(fullfile(review,'before.png')) && isfile(fullfile(review,'after.png')), ...
        'Incomplete layout review.');
    clear view
    assert(st.depth()==0 && ~st.canRedo(),'Preview changed the input history.');
    applied=simunanju.applyLayoutInPlace(r,ctx);
    assert(applied.undo && st.depth()==1 && st.canUndo() && ~st.canRedo(),'Expected exactly one layout command.');
    verify(scope,goal,ids);
    st.undo(); verify(scope,before,ids);
    assert(st.depth()==0 && ~st.canUndo() && st.canRedo(),'Undo did not restore the original history.');
    st.redo(); verify(scope,goal,ids);
    assert(st.depth()==1 && st.canUndo() && ~st.canRedo(),'Redo did not restore the layout command.');
    row.complete=goal.metrics; row.status='ok';
catch err
    % Keep actual stage diagnostics even when validation or replay fails.
    if isempty(row.totalSeconds), row.totalSeconds=toc(t); end
    row.reason=err.message;
end
end

function [scope,owner]=ownLoad(file)
[~,scope]=fileparts(file);
assert(~bdIsLoaded(scope),'Refusing to borrow a loaded model: %s',scope);
h=load_system(file); owner=onCleanup(@()close_system(h,0));
end

function forgetStack(scope,st)
reg=simunanju.undo.ActionStack.registry();
if isKey(reg,scope) && reg(scope)==st, remove(reg,scope); end
end

function [f,q]=frame(scope)
[f.semantic,f.geometry,f.tree]=simunanju.layout.diagramSignature(scope);
f.style=simunanju.layout.styleSnapshot(scope);
canvas=simunanju.layout.selectionGuard(scope,strings(0,1)); f.notes=canvas.annotations;
q=simunanju.metrics.layoutMetrics(scope); f.metrics=summary(q);
end

function ids=lineIds(scope)
ids=sort(find_system(scope,'SearchDepth',1,'FindAll','on','FollowLinks','off','Type','line'));
end

function verify(scope,expected,ids)
assert(isequaln(frame(scope),expected) && isequal(lineIds(scope),ids), ...
    'Live diagram did not reproduce the exact frame on the original line tree.');
end

function m=summary(q)
fields={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings', ...
    'numBends','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops','totalLineLength','layoutArea'};
m=struct();
for k=1:numel(fields)
    v=q.(fields{k});
    assert(isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v) && v>=0,'Invalid measurement: %s',fields{k});
    m.(fields{k})=v;
end
end
