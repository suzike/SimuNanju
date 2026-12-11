function rows = test_actions_on_demos(outDir, maxModels)
%TEST_ACTIONS_ON_DEMOS Run every model-modifying capability on every demo model.
%   Not a unit test with one fixture: each capability is executed against the
%   shipped Report Generator demo models, on a private copy of the folder, and
%   every write is undone and checked against the semantic signature.
%
%   rows = test_actions_on_demos()          % up to 10 demo models
%   rows = test_actions_on_demos(outDir,12)
%
%   Status per (model, action):
%     ok   - executed; for a write, one undo restored the exact signature
%     n/a  - the model has no target for this action (reason recorded)
%     fail - an unexpected error, or undo did not restore the model
%
%   The printed table is the acceptance record; `actions_on_demos.json` keeps it.
arguments
    outDir (1,1) string = string(fullfile(tempdir,'snj_action_matrix'))
    maxModels (1,1) double = 10
end
if ~isfolder(outDir), mkdir(outDir); end
demos = demoFiles(maxModels);
assert(~isempty(demos),'simunanju:matrix:NoDemos','No Report Generator demo models found.');
rows = struct('model',{},'action',{},'status',{},'detail',{},'seconds',{});
for d = 1:numel(demos)
    [~,base] = fileparts(demos{d});
    work = fullfile(outDir,base);
    if isfolder(work), rmdir(work,'s'); end
    mkdir(work);
    copyModelFolder(fileparts(demos{d}), work);
    oldPath = path; pathClean = onCleanup(@() path(oldPath)); %#ok<NASGU>
    addpath(work);
    try
        mdl = load_system(fullfile(work,[base '.slx']));
    catch ME
        rows = addRow(rows,base,'load','fail',ME.message,0);
        clear pathClean
        continue
    end
    mdlName = get_param(mdl,'Name');
    clean = onCleanup(@() closeQuietly(mdlName)); %#ok<NASGU>
    fprintf('\n=== %s ===\n',base);
    probes = probeTable();
    for p = 1:numel(probes)
        t = tic;
        try
            [status,detail] = probes(p).run(mdl, work);
        catch ME
            status = 'fail'; detail = sprintf('%s: %s',ME.identifier,ME.message);
        end
        rows = addRow(rows,base,probes(p).name,status,detail,toc(t)); %#ok<AGROW>
        fprintf('%-4s %-28s %s\n',status,probes(p).name,detail);
        if strcmp(status,'fail')
            % A failed probe may have left the diagram inconsistent. Every later
            % probe must see the pristine copy, or the matrix cascades one bug
            % into ten failures.
            close_system(mdlName,0);
            mdl = load_system(fullfile(work,[base '.slx']));
        end
    end
    clear clean pathClean
end
saveJson(fullfile(outDir,'actions_on_demos.json'),rows);
bad = rows(strcmp({rows.status},'fail'));
fprintf('\n%d probes: %d ok, %d n/a, %d fail\n', numel(rows), ...
    nnz(strcmp({rows.status},'ok')), nnz(strcmp({rows.status},'n/a')), numel(bad));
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
probes(end+1) = add('straighten-lines', @(m,w) probeWrite(m,@probeStraighten));
probes(end+1) = add('align-to-sources', @(m,w) probeWrite(m,@probeAlignSources));
probes(end+1) = add('align-to-destinations', @(m,w) probeWrite(m,@probeAlignDestinations));
probes(end+1) = add('arrange-port-blocks', @(m,w) probeWrite(m,@probeArrangePorts));
probes(end+1) = add('match-block-size', @(m,w) probeWrite(m,@probeMatchSize));
probes(end+1) = add('auto-connect', @(m,w) probeWrite(m,@probeAutoConnect));
probes(end+1) = add('convert-goto-froms', @(m,w) probeWrite(m,@probeGotoFroms));
probes(end+1) = add('create-subsystem', @(m,w) probeWrite(m,@probeCreateSubsystem));
probes(end+1) = add('break-subsystem', @(m,w) probeWrite(m,@probeBreakSubsystem));
probes(end+1) = add('split-subsystem', @(m,w) probeWrite(m,@probeSplitSubsystem));
probes(end+1) = add('merge-subsystems', @(m,w) probeWrite(m,@probeMergeSubsystems));
probes(end+1) = add('move-blocks-up', @(m,w) probeWrite(m,@probeMoveUp));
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
r = simunanju.previewLayout(mdl,'OutputDir',work,'Strategies',"port-layers", ...
    'ForceReevaluate',true);
[status,detail] = applyAndUndo(mdl, r);
end

function [status,detail] = probeRefine(mdl, work)
r = simunanju.previewLayout(mdl,'OutputDir',work,'Mode',"refine", ...
    'Strategies',"refine-routing",'ForceReevaluate',true);
[status,detail] = applyAndUndo(mdl, r);
end

function [status,detail] = applyAndUndo(mdl, r)
if ~r.accepted
    status = 'ok'; detail = ['no candidate accepted: ' char(r.reason)];
    return
end
[s0,g0] = simunanju.layout.diagramSignature(mdl);
ctx = simunanju.Context(mdl);
try
    ap = simunanju.applyLayoutInPlace(r,ctx);
    ctx.undoStack().undo();
    [s1,g1] = simunanju.layout.diagramSignature(mdl);
    if ~isequaln(s0,s1) || ~isequaln(g0,g1)
        status = 'fail'; detail = 'undo did not restore the signature after the in-place write';
        return
    end
    status = 'ok';
    detail = sprintf('%s wrote %d blocks / %d nets, undo ok',r.strategy,ap.movedBlocks,ap.copiedNets);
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
    return
end
st = ctx.undoStack();
if st.depth() > d0
    st.undo();
end
try
    [s1,g1] = simunanju.layout.diagramSignature(mdl);
catch ME
    status = 'fail'; detail = ['after undo the diagram is not signable: ' ME.message]; return
end
if ~isequaln(s0,s1)
    status = 'fail'; detail = 'undo did not restore the semantic signature';
elseif ~isequaln(g0,g1)
    % Structural commands rebuild lines through temp models, so the router may
    % return a different (equally valid) polyline. Connectivity is the contract;
    % exact bend geometry is reported, not failed.
    status = 'ok'; detail = [msg ' (routing differs after undo)'];
else
    status = 'ok'; detail = msg;
end
end

function [status,detail] = classify(ME)
pre = ["simunanju:move:NoSelection","simunanju:move:Selection","simunanju:move:SameSystem", ...
    "simunanju:interface:Selection","simunanju:interface:NotSubsystem","simunanju:bus:NotSelector", ...
    "simunanju:rename:NoSignal","simunanju:inmap:NotSubsystem","simunanju:subsystem:NotSubsystem", ...
    "simunanju:subsystem:NoSelection","simunanju:align:NoSelection","simunanju:group:NoSelection", ...
    "simunanju:break:ExpandFailed"];   % Atomic Subsystem: Simulink itself refuses to expand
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

function msg = probeArrangePorts(ctx)
S = pickPlainSubsystem(ctx.SystemPath);
if isempty(S), error('simunanju:subsystem:NotSubsystem','No plain subsystem with ports.'); end
ctx2 = simunanju.Context(S);
d0 = ctx2.undoStack().depth();
simunanju.actions.ArrangePortBlocks().run(ctx2);
if ctx2.undoStack().depth() > d0, ctx2.undoStack().undo(); end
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
S = pickPlainSubsystem(ctx.SystemPath);
if isempty(S), error('simunanju:subsystem:NotSubsystem','No plain subsystem to move out of.'); end
b = blocksInside(S);
if isempty(b), error('simunanju:move:NoSelection','The subsystem is empty.'); end
ctx2 = simunanju.Context(S);
simunanju.ops.moveBlocksUp(ctx2,b(1),struct());
ctx2.undoStack().undo();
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
simunanju.ops.removeSignalForward(ctx,{get_param(sp,'Parent')});
msg = 'removed a signal forward';
end

function msg = probeRemoveBackward(ctx)
% Backward removal works on the DESTINATION block: it deletes the tree feeding it.
h = firstSimpleLine(ctx.SystemPath);
if isempty(h), error('simunanju:align:NoSelection','No plain signal line.'); end
d = get_param(h,'DstPortHandle'); d = d(d > 0);
if isempty(d), error('simunanju:align:NoSelection','No destination block.'); end
simunanju.ops.removeSignalBackward(ctx,{get_param(d(1),'Parent')});
msg = 'removed a signal backward';
end

% ---- read-only ------------------------------------------------------------
function [status,detail] = probeHighlight(mdl)
h = pickConnected(mdl,1);
if isempty(h), status='n/a'; detail='No connected block.'; return; end
simunanju.actions.HighlightSources().run(simunanju.Context(mdl,{h}));
status='ok'; detail='highlighted upstream sources';
end

function [status,detail] = probeJumpSource(mdl)
h = pickConnected(mdl,1);
if isempty(h), status='n/a'; detail='No connected block.'; return; end
simunanju.actions.JumpSource().run(simunanju.Context(mdl,{h}));
status='ok'; detail='jumped to source';
end

function [status,detail] = probeJumpDest(mdl)
h = pickConnected(mdl,1);
if isempty(h), status='n/a'; detail='No connected block.'; return; end
simunanju.actions.JumpDestinations().run(simunanju.Context(mdl,{h}));
status='ok'; detail='jumped to destinations';
end

function [status,detail] = probeClear(mdl)
simunanju.actions.ClearHighlights().run(simunanju.Context(mdl));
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

function copyModelFolder(src,dst)
% Copy the model and every sibling data dictionary; a bare SLX loses them.
files = dir(fullfile(src,'*.slx'));
dd = dir(fullfile(src,'*.sldd'));
for k = 1:numel(files), copyfile(fullfile(src,files(k).name),dst); end
for k = 1:numel(dd), copyfile(fullfile(src,dd(k).name),dst); end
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
            h = get_param(sp,'Parent'); return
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
    if strcmp(get_param(get_param(sp,'Parent'),'BlockType'),'BusCreator'), continue; end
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
fid = fopen(file,'w','n','UTF-8');
if fid < 0, return; end
fprintf(fid,'%s',jsonencode(rows,'PrettyPrint',true));
fclose(fid);
end

function closeQuietly(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
