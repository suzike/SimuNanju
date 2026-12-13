function rows = test_actions_on_demos(outDir, maxModels, subset)
%TEST_ACTIONS_ON_DEMOS A fresh uniquely named diagram per (demo, action).
% Use a new directory. No-op and unsupported cases are not successful writes.
%   rows = test_actions_on_demos(string(tempname),12,"merge-subsystems");
arguments
    outDir (1,1) string = string(tempname)
    maxModels (1,1) double {mustBePositive,mustBeInteger} = 12
    subset string = "all"
end
assert(batchStartupOptionUsed,'simunanju:test:BatchRequired','Use an isolated -batch process.');
if ~isfolder(outDir),[ok,msg]=mkdir(outDir);assert(ok,'%s',msg);end
report=fullfile(outDir,'actions_on_demos.json');assert(~isfile(report),'Choose a fresh output directory.');
demos=demoFiles(maxModels);assert(numel(demos)==min(12,maxModels),'Report Generator demos missing.');
oldPath=path; pathClean=onCleanup(@()path(oldPath));addpath(fileparts(demos{1}),'-end');
probes=probeTable();
if ~isequal(subset,"all")
    assert(~isempty(subset) && all(ismember(subset(:),string({probes.name}))),'Unknown matrix action.');
    probes=probes(ismember(string({probes.name}),subset));
end
rows=struct('model',{},'action',{},'status',{},'detail',{},'seconds',{});
for d=1:numel(demos)
    [~,base]=fileparts(demos{d}); fprintf('\n=== %s ===\n',base);
    hash=Simulink.getFileChecksum(demos{d});
    for p=1:numel(probes)
        t=tic;
        try
            [status,detail]=oneProbe(demos{d},probes(p));
        catch ME
            status='fail'; detail=sprintf('%s: %s',ME.identifier,ME.message);
            fprintf(2,'%s\n',getReport(ME,'extended','hyperlinks','off'));
        end
        rows=addRow(rows,base,probes(p).name,status,detail,toc(t));
        fprintf('%-7s %-28s %s\n',status,probes(p).name,detail);
    end
    assert(strcmp(hash,Simulink.getFileChecksum(demos{d})),'Shipped demo changed.');
    saveJson(report,rows);
end
bad = rows(strcmp({rows.status},'fail'));
fprintf('\n%d probes: %d ok, %d n/a, %d no-op, %d fail\n', numel(rows), ...
    nnz(strcmp({rows.status},'ok')), nnz(strcmp({rows.status},'n/a')),nnz(strcmp({rows.status},'no-op')),numel(bad));
for k = 1:numel(bad)
    fprintf('FAIL %s / %s: %s\n',bad(k).model,bad(k).action,bad(k).detail);
end
end

% ---------------------------------------------------------------------------
function probes = probeTable()
probes = struct('name',{},'run',{});
add = @(name,f) struct('name',name,'run',f);
probes(end+1) = add('auto-layout', @probeAuto);
probes(end+1) = add('refine-layout', @probeRefine);
probes(end+1) = add('complete-layout', @probeComplete);
probes(end+1) = add('straighten-lines', @(m,w) probeWrite(m,@probeStraighten));
probes(end+1) = add('align-to-sources', @(m,w) probeWrite(m,@probeAlignSources));
probes(end+1) = add('align-to-destinations', @(m,w) probeWrite(m,@probeAlignDestinations));
probes(end+1) = add('arrange-port-blocks', @(m,w) probeChild(m,@probeArrangePorts));
probes(end+1) = add('match-block-size', @(m,w) probeWrite(m,@probeMatchSize));
probes(end+1) = add('auto-connect', @(m,w) probeWrite(m,@probeAutoConnect));
probes(end+1) = add('convert-goto-froms', @(m,w) probeWrite(m,@probeGotoFroms));
probes(end+1) = add('create-subsystem', @(m,w) probeWrite(m,@probeCreateSubsystem));
probes(end+1) = add('break-subsystem', @(m,w) probeWrite(m,@probeBreakSubsystem));
probes(end+1) = add('split-subsystem', @(m,w) probeWrite(m,@probeSplitSubsystem));
probes(end+1) = add('merge-subsystems', @(m,w) probeWrite(m,@probeMergeSubsystems));
probes(end+1) = add('move-blocks-up', @(m,w) probeChild(m,@probeMoveUp));
probes(end+1) = add('move-blocks-down', @(m,w) probeWrite(m,@probeMoveDown));
probes(end+1) = add('move-interface', @(m,w) probeWrite(m,@probeMoveInterface));
probes(end+1) = add('rename-forward', @(m,w) probeWrite(m,@probeRename));
probes(end+1) = add('remove-signal-forward', @(m,w) probeWrite(m,@probeRemoveForward));
probes(end+1) = add('remove-signal-backward', @(m,w) probeWrite(m,@probeRemoveBackward));
probes(end+1) = add('highlight-sources', @(m,w) probeHighlight(m));
probes(end+1) = add('jump-to-source', @(m,w) probeJumpSource(m));
probes(end+1) = add('jump-to-destinations', @(m,w) probeJumpDest(m));
probes(end+1) = add('clear-highlights', @(m,w) probeClear(m));
end

% ---- layout ---------------------------------------------------------------
function [status,detail] = probeAuto(mdl, work)
r = simunanju.previewLayout(mdl,'OutputDir',work,'OpenPreview',false,'Mode',"auto", ...
    'ForceReevaluate',true);
[status,detail] = applyAndUndo(mdl, r);
end

function [status,detail] = probeRefine(mdl, work)
r = simunanju.previewLayout(mdl,'OutputDir',work,'Mode',"refine", ...
    'OpenPreview',false,'ForceReevaluate',true);
[status,detail] = applyAndUndo(mdl, r);
end

function [status,detail]=probeComplete(mdl,work)
r=simunanju.previewLayout(mdl,'OutputDir',work,'Mode',"complete", ...
    'OpenPreview',false,'ForceReevaluate',true);
[status,detail]=applyAndUndo(mdl,r);
end

function [status,detail] = applyAndUndo(mdl, r)
if ~r.accepted
    status = 'no-op'; detail = ['no candidate accepted: ' char(r.reason)];
    return
end
[s0,g0] = simunanju.layout.diagramSignature(mdl);
ctx = simunanju.Context(mdl);
try
    ap = simunanju.applyLayoutInPlace(r,ctx); st=ctx.undoStack();
    assert(ap.undo && st.depth()==1,'No live write or undo record.');
    [sApplied,gApplied]=simunanju.layout.diagramSignature(mdl);
    assert(isequaln(s0,sApplied),'Layout changed semantics.');
    st.undo();
    [s1,g1] = simunanju.layout.diagramSignature(mdl);
    if ~isequaln(s0,s1) || ~isequaln(g0,g1)
        status = 'fail'; detail = 'undo did not restore the signature after the in-place write';
        return
    end
    st.redo(); [s2,g2]=simunanju.layout.diagramSignature(mdl);
    assert(st.depth()==1 && isequaln(s2,sApplied) && isequaln(g2,gApplied),'Redo drifted from the actual layout.');
    status = 'ok';
    detail = sprintf('%s wrote %d blocks / %d nets, undo and redo ok',r.strategy,ap.movedBlocks,ap.copiedNets);
catch ME
    status = 'fail'; detail = ME.message;
end
end

% ---- write probes ---------------------------------------------------------
function [status,detail] = probeWrite(mdl, f)
[s0,g0] = simunanju.layout.diagramSignature(mdl);
ctx = simunanju.Context(mdl);
d0 = ctx.undoStack().depth();
try
    msg = f(ctx);
catch ME
    [status,detail] = classify(ME);
    [unchanged,geometry]=simunanju.layout.diagramSignature(mdl);
    if ~isequaln(s0,unchanged) || ~isequaln(g0,geometry) || ctx.undoStack().depth()~=d0
        status='fail';detail=['Refusal changed the canvas: ' detail];
    end
    return
end
st = ctx.undoStack();
wrote=st.depth()>d0;
if wrote
    assert(st.depth()==d0+1,'Expected exactly one undo command.');
    [changed,changedGeo]=simunanju.layout.diagramSignature(mdl);
    st.undo();
end
[s1,g1]=simunanju.layout.diagramSignature(mdl);
if ~isequaln(s0,s1)
    status='fail';detail=['undo mismatch: ' differences(s0,s1)];return
end
if wrote
    st.redo(); [s2,g2]=simunanju.layout.diagramSignature(mdl);
    if ~isequaln(changed,s2),status='fail';detail=['redo mismatch: ' differences(changed,s2)];return;end
    st.undo(); [s3,g3]=simunanju.layout.diagramSignature(mdl);
    if ~isequaln(s0,s3),status='fail';detail=['second undo mismatch: ' differences(s0,s3)];return;end
    if ~isequaln(g0,g1),status='fail';detail=['undo geometry: ' differences(g0,g1)];return;end
    if ~isequaln(changedGeo,g2),status='fail';detail=['redo geometry: ' differences(changedGeo,g2)];return;end
    if ~isequaln(g0,g3),status='fail';detail=['second undo geometry: ' differences(g0,g3)];return;end
    if isequaln(s0,changed) && isequaln(g0,changedGeo)
        status='no-op';detail=[msg ' (no top-level change)'];return
    end
else
    if ~isequaln(g0,g1),status='fail';detail='write without undo';return;end
    status='no-op';detail=msg;return
end
status='ok';detail=msg;
end

function detail=differences(a,b)
parts=strings(0,1);
for key=fieldnames(a).'
    k=key{1};if isequaln(a.(k),b.(k)),continue;end
    left=a.(k); right=b.(k); desc=string(k);
    if isstring(left)
        lost=setdiff(left,right); extra=setdiff(right,left);
        if ~isempty(lost),desc=desc+" lost="+lost(1);end
        if ~isempty(extra),desc=desc+" extra="+extra(1);end
    elseif iscell(left)
        for j=1:min(numel(left),numel(right))
            if ~isequaln(left{j},right{j})
                desc=desc+" at "+j+": "+string(jsonencode(left{j}))+" vs "+string(jsonencode(right{j}));break
            end
        end
    end
    parts(end+1)=extractBefore(desc+" ",min(strlength(desc)+1,420)); %#ok<AGROW>
end
detail=char(strjoin(parts,'; '));
end

function [status,detail] = classify(ME)
pre = ["simunanju:move:NoSelection","simunanju:move:Selection","simunanju:move:SameSystem", ...
    "simunanju:interface:Selection","simunanju:interface:NotSubsystem","simunanju:bus:NotSelector", ...
    "simunanju:rename:NoSignal","simunanju:inmap:NotSubsystem","simunanju:subsystem:NotSubsystem", ...
    "simunanju:subsystem:NoSelection","simunanju:align:NoSelection","simunanju:group:NoSelection", ...
    "simunanju:break:Atomic","simunanju:rename:BusElement","simunanju:structure:Dashboard"]; % Explicit, pre-write restrictions only
if any(strcmp(ME.identifier,pre))
    status = 'n/a'; detail = ME.message;
else
    status = 'fail'; detail = sprintf('%s: %s',ME.identifier,ME.message);
end
end

function msg = probeStraighten(ctx)
h = pickConnected(ctx.SystemPath,1);
if isempty(h), error('simunanju:align:NoSelection','No connected block to straighten.'); end
simunanju.ops.straightenLines(ctx,h,struct());
msg = sprintf('%d block(s)',numel(h));
end

function msg = probeAlignSources(ctx)
h = pickConnected(ctx.SystemPath,1);
if isempty(h), error('simunanju:align:NoSelection','No connected block.'); end
simunanju.ops.alignBlocksToPorts(ctx,h,"sources",struct());
msg = 'aligned to sources';
end

function msg = probeAlignDestinations(ctx)
h = pickConnected(ctx.SystemPath,1);
if isempty(h), error('simunanju:align:NoSelection','No connected block.'); end
simunanju.ops.alignBlocksToPorts(ctx,h,"destinations",struct());
msg = 'aligned to destinations';
end

function [status,detail]=probeChild(mdl,operation)
S=pickPlainSubsystem(getfullname(mdl));
if isempty(S),status='n/a';detail='No writable subsystem with ports.';return;end
[parent,geo]=simunanju.layout.diagramSignature(mdl);
[status,detail]=probeWrite(S,operation);
[now,actual]=simunanju.layout.diagramSignature(mdl);
if ~isequaln(parent,now) || ~isequaln(geo,actual)
    status='fail';detail=[detail ' | Parent: ' differences(parent,now) ' ' differences(geo,actual)];
end
end

function msg = probeArrangePorts(ctx)
simunanju.actions.ArrangePortBlocks().run(ctx);
msg = 'arranged port blocks in a subsystem';
end

function msg = probeMatchSize(ctx)
h = firstOfType(ctx.SystemPath,{'Constant','Goto','From','DataTypeConversion'});
if isempty(h), error('simunanju:align:NoSelection','No block with icon text.'); end
r = simunanju.ops.matchBlockSizeToIconText(ctx,h,struct('Padding',6,'UniformByType',false));
msg = sprintf('resized %d',numel(r.resized));
end

function msg = probeAutoConnect(ctx)
r = simunanju.ops.autoConnect(ctx,struct());
msg = sprintf('%d line(s) connected',numel(r.added));
end

function msg = probeGotoFroms(ctx)
simunanju.ops.convertGotoFroms(ctx,[]);
msg = 'converted whatever was resolvable';
end

function msg = probeCreateSubsystem(ctx)
h = pickConnected(ctx.SystemPath,2);
if numel(h) < 1, error('simunanju:subsystem:NoSelection','No blocks to group.'); end
r = simunanju.ops.createSubsystemFromBlocks(ctx,h,struct('Name','SNJMatrixSub'));
msg = sprintf('%s with %d in / %d out',r.created,numel(r.inPorts),numel(r.outPorts));
end

function msg = probeBreakSubsystem(ctx)
S = pickPlainSubsystem(ctx.SystemPath);
if isempty(S), error('simunanju:subsystem:NotSubsystem','No plain subsystem to break.'); end
r = simunanju.ops.breakSubsystem(ctx,{S});
msg = sprintf('%s expanded (%d blocks)',r.expanded,numel(r.blocks));
end

function msg = probeSplitSubsystem(ctx)
h = pickConnected(ctx.SystemPath,2);
if numel(h) < 1, error('simunanju:subsystem:NoSelection','No blocks to split off.'); end
r = simunanju.ops.splitSubsystemParallel(ctx,h,struct('Name','SNJMatrixSplit'));
msg = sprintf('%s created',r.created);
end

function msg = probeMergeSubsystems(ctx)
subs = plainSubsystems(ctx.SystemPath);
if numel(subs) < 2, error('simunanju:subsystem:NotSubsystem','Fewer than two plain subsystems.'); end
r = simunanju.ops.mergeSubsystems(ctx,subs(1:2),struct('IntoIndex',1));
msg = sprintf('%s into %s',r.source,r.target);
end

function msg = probeMoveUp(ctx)
b=blocksInside(char(ctx.SystemPath));
if isempty(b), error('simunanju:move:NoSelection','The subsystem is empty.'); end
simunanju.ops.moveBlocksUp(ctx,b(1),struct());
msg = 'moved one block up and back';
end

function msg = probeMoveDown(ctx)
b = blocksInside(ctx.SystemPath);
T = pickPlainSubsystem(ctx.SystemPath);
if isempty(T) || numel(b) < 2, error('simunanju:move:NoSelection','No target subsystem or too few blocks.'); end
keep = b(~strcmp(b,T));
if isempty(keep), error('simunanju:move:NoSelection','Nothing outside the target subsystem.'); end
simunanju.ops.moveBlocksDown(ctx,keep(1),struct('Target',T));
msg = 'moved one block into a child subsystem';
end

function msg = probeMoveInterface(ctx)
S = pickPlainSubsystem(ctx.SystemPath);
if isempty(S), error('simunanju:interface:NotSubsystem','No plain subsystem.'); end
S = char(S);
for dir = ["in","out"]
    if strcmp(dir,'in'), type = 'Inport'; else, type = 'Outport'; end
    p = find_system(S,'SearchDepth',1,'Type','Block','BlockType',type);
    if numel(p) >= 2
        p = sort(p(:));
        names = string(get_param(p,'Name'));
        simunanju.ops.moveInterface(ctx,S,struct('Direction',dir,'Order',flipud(names)));
        msg = sprintf('%s ports reordered (%s)',dir,type);
        return
    end
end
error('simunanju:interface:NotSubsystem','The subsystem has fewer than two ports on both sides.');
end

function msg = probeRename(ctx)
h = firstNamedSignalSource(ctx.SystemPath);
if isempty(h), error('simunanju:rename:NoSignal','No named signal line.'); end
simunanju.ops.renameForward(ctx,h,struct('NewName',"snjMatrixRename"));
msg = 'renamed a signal forward';
end

function msg = probeRemoveForward(ctx)
% Forward removal works on the SOURCE block: it deletes that block's output tree.
h = firstSimpleLine(ctx.SystemPath);
if isempty(h), error('simunanju:align:NoSelection','No plain signal line.'); end
r = h; while get_param(r,'LineParent') ~= -1, r = get_param(r,'LineParent'); end
sp = get_param(r,'SrcPortHandle');
if isempty(sp) || sp <= 0, error('simunanju:align:NoSelection','No source block.'); end
simunanju.ops.removeSignalForward(ctx,{get_param(sp,'Parent')},struct('Port',get_param(sp,'PortNumber')));
msg = 'removed a signal forward';
end

function msg = probeRemoveBackward(ctx)
% Backward removal works on the DESTINATION block: it deletes the tree feeding it.
h = firstSimpleLine(ctx.SystemPath);
if isempty(h), error('simunanju:align:NoSelection','No plain signal line.'); end
d = get_param(h,'DstPortHandle'); d = d(d > 0);
if isempty(d), error('simunanju:align:NoSelection','No destination block.'); end
simunanju.ops.removeSignalBackward(ctx,{get_param(d(1),'Parent')},struct('Port',get_param(d(1),'PortNumber')));
msg = 'removed a signal backward';
end

% ---- read-only ------------------------------------------------------------
function [status,detail] = probeHighlight(mdl)
h = pickConnected(getfullname(mdl),1);
if isempty(h), status='n/a'; detail='No connected block.'; return; end
simunanju.actions.HighlightSources().run(simunanju.Context(mdl,h));
assert(strcmp(get_param(h{1},'HiliteAncestors'),'find'),'Missing source highlight.');
status='ok'; detail='highlighted upstream sources';
end

function [status,detail] = probeJumpSource(mdl)
h = pickConnected(getfullname(mdl),1);
if isempty(h), status='n/a'; detail='No connected block.'; return; end
simunanju.actions.JumpSource().run(simunanju.Context(mdl,h));
assert(strcmp(get_param(h{1},'HiliteAncestors'),'find'),'Missing upstream highlight.');
status='ok'; detail='jumped to source';
end

function [status,detail] = probeJumpDest(mdl)
h = pickConnected(getfullname(mdl),1);
if isempty(h), status='n/a'; detail='No connected block.'; return; end
simunanju.actions.JumpDestinations().run(simunanju.Context(mdl,h));
assert(strcmp(get_param(h{1},'HiliteAncestors'),'find'),'Missing destination highlight.');
status='ok'; detail='jumped to destinations';
end

function [status,detail] = probeClear(mdl)
h=pickConnected(getfullname(mdl),1);
if isempty(h),status='n/a';detail='No connected block.';return;end
hilite_system(h{1},'find');assert(strcmp(get_param(h{1},'HiliteAncestors'),'find'));
simunanju.actions.ClearHighlights().run(simunanju.Context(mdl));
assert(strcmp(get_param(h{1},'HiliteAncestors'),'none'),'Highlight was not cleared.');
status='ok'; detail='highlights cleared';
end

% ---- model helpers --------------------------------------------------------
function files = demoFiles(n)
% The same shipped demos the quality benchmark uses, minus the annotation-only
% page that has no blocks. Ordered by how much structure they exercise.
folder = fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
names = { 'slrgex_f14.slx'; 'slrgex_sf_climate_control.slx'; 'slrgex_fuelsys.slx'; ...
    'slrgex_stt_boiler.slx'; 'slrgex_sf_car.slx'; 'slrgex_vdp.slx'; ...
    'slrgex_slexLawOfLargeNumbersExample.slx'; 'slrgex_cfunction.slx'; ...
    'slrgex_radar_eml.slx'; 'slrgex_sltestTestSequenceDebouncerExample.slx'; ...
    'slrgex_fuelsys_fuel_rate_control.slx'; 'slrgex_ccaller.slx' };
n = min(n,numel(names));
files = cell(1,n);
for k = 1:n, files{k} = fullfile(folder,names{k}); end
files = files(cellfun(@isfile,files));
end

function [status,detail]=oneProbe(source,probe)
[file,files]=diagnosticCopy(source,false); %#ok<ASGLU>
[~,name]=fileparts(file); hash=Simulink.getFileChecksum(file);
h=load_system(file); owner=onCleanup(@()closeProbe(name,h));
assert(strcmp(get_param(h,'FileName'),file) && strcmp(get_param(h,'Dirty'),'off'));
[status,detail]=probe.run(h,fileparts(file));
assert(strcmp(Simulink.getFileChecksum(file),hash),'Action saved its input.');
end

function closeProbe(name,h)
if ishandle(h) && strcmp(getfullname(h),name), close_system(h,0);end
reg=simunanju.undo.ActionStack.registry(); ids=keys(reg);
owned=ids(strcmp(ids,name) | startsWith(ids,[name '/']));
if ~isempty(owned),remove(reg,owned);end
end

function b = blocksInside(sys)
b = find_system(sys,'SearchDepth',1,'Type','block','Parent',sys);
b = sort(b(:));
end

function b = pickConnected(sys,n)
% Up to n blocks that have both a line into and out of them.
b = blocksInside(sys);
keep = false(size(b));
for k = 1:numel(b)
    ph = get_param(b{k},'PortHandles');
    inOK = ~isempty(ph.Inport) && any(arrayfun(@(p) p>0 && get_param(p,'Line')>0, ph.Inport(:)));
    outOK = ~isempty(ph.Outport) && any(arrayfun(@(p) p>0 && get_param(p,'Line')>0, ph.Outport(:)));
    keep(k) = inOK && outOK;
end
b = b(keep);
b = b(1:min(n,numel(b)))';
end

function b = firstOfType(sys,types)
b = blocksInside(sys);
for k = 1:numel(b)
    if any(strcmp(get_param(b{k},'BlockType'),types)), b = b(k); return; end
end
b = [];
end

function S = pickPlainSubsystem(sys)
S = [];
subs = plainSubsystems(sys);
for k = 1:numel(subs)
    if ~isempty(find_system(subs{k},'SearchDepth',1,'Type','Block','BlockType','Inport')) || ...
            ~isempty(find_system(subs{k},'SearchDepth',1,'Type','Block','BlockType','Outport'))
        S = subs{k}; return
    end
end
end

function subs = plainSubsystems(sys)
subs = find_system(sys,'SearchDepth',1,'Type','block','Parent',sys,'BlockType','SubSystem');
subs = sort(subs(:));
keep = false(size(subs));
for k = 1:numel(subs)
    keep(k) = strcmp(get_param(subs{k},'Mask'),'off') && strcmp(get_param(subs{k},'StaticLinkStatus'),'none') && ...
        strcmp(get_param(subs{k},'Permissions'),'ReadWrite') && strcmpi(get_param(subs{k},'SFBlockType'),'NONE') && ...
        isempty(get_param(subs{k},'ReferencedSubsystem')) && strcmp(get_param(subs{k},'Variant'),'off');
end
subs = subs(keep);
end

function h = firstNamedSignalSource(sys)
h = [];
ls = find_system(sys,'SearchDepth',1,'FindAll','on','Type','line');
for k = 1:numel(ls)
    if ~isempty(get_param(ls(k),'Name'))
        sp = get_param(ls(k),'SrcPortHandle');
        if isscalar(sp) && sp > 0
                h = ls(k); return  % the actual named net, not every output of its driver
        end
    end
end
end

function h = firstSimpleLine(sys)
h = [];
ls = find_system(sys,'SearchDepth',1,'FindAll','on','Type','line');
for k = 1:numel(ls)
    r = ls(k);
    while get_param(r,'LineParent') ~= -1, r = get_param(r,'LineParent'); end
    sp = get_param(r,'SrcPortHandle');
    if ~isscalar(sp) || sp <= 0, continue; end
    if ismember(get_param(get_param(sp,'Parent'),'BlockType'),{'BusCreator','BusSelector'}) || ...
            ~strcmpi(get_param(sp,'PortType'),'outport'), continue; end
    d = get_param(ls(k),'DstPortHandle');
    if isempty(d) || any(d <= 0), continue; end
    h = ls(k); return
end
end

function rows = addRow(rows,model,action,status,detail,secs)
rows(end+1) = struct('model',model,'action',action,'status',status, ...
    'detail',detail,'seconds',secs);
end

function saveJson(file,rows)
fid=fopen(file,'w','n','UTF-8'); assert(fid>=0,'Cannot write action matrix.');
closer=onCleanup(@()fclose(fid));
fprintf(fid,'%s',jsonencode(rows,'PrettyPrint',true));
end
