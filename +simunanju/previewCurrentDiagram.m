function r = previewCurrentDiagram(scope,opts)
%PREVIEWCURRENTDIAGRAM Preview one live diagram without saving or editing it.
%   r = simunanju.previewCurrentDiagram(gcs,'OutputDir',folder,'OpenPreview',false)
%   This is a diagram-only copy, not a replacement model: configuration,
%   model workspace, dictionary and project context are not transferred.
%   The editor selection is left alone. Pass Selection to limit the scope.
%   For an accepted result, load_system(r.source) and load_system(r.file)
%   before calling writeLayoutReview. r.scope is the saved *baseline* layer;
%   r.sourceScope identifies the caller's live diagram. Only OpenPreview=true
%   leaves the winner open. No files are published on rejection/cancellation.
arguments
    scope
    opts.OutputDir (1,1) string {mustBeNonzeroLengthText} = string(fullfile(tempdir,'SimuNanjuPreviews'))
    opts.OpenPreview (1,1) logical = true
    opts.Mode
    opts.Selection
    opts.IncludeBlocksWithoutPorts
    opts.OptimizeBlockHeights
    opts.OptimizeRefineHeights
    opts.RefineMaxShift
    opts.Style
    opts.ApplyStyle
    opts.Strategies
    opts.HGap
    opts.VGap
    opts.PortMargin
    opts.OrderIterations
    opts.OnProgress
    opts.IsCancelled
end
scope = getfullname(get_param(scope,'Handle')); root = bdroot(scope);
checkScope(scope,root);
checkContents(scope);
if isfield(opts,'Selection') && ~isempty(opts.Selection)
    targets=simunanju.layout.resolveLayoutTargets(scope,opts.Selection,true);
    opts.Selection=targets.names; % handles/absolute paths belong to the live graph
end
before = snapshot(scope,root);
liveBaseline = simunanju.metrics.layoutMetrics(scope);
args = namedargs2cell(rmfield(opts,{'OutputDir','OpenPreview'}));
work = tempname; makePrivateDir(work);
cleanup = onCleanup(@() rmdir(work,'s')); % Only this call's private directory.
[r,offset,residual,exact] = compareCopy(scope,root,before,work,args);
assertUnchanged(scope,root,before);
r.kind = 'diagram-only'; r.sourceScope = scope; r.sourceFile = before.file; r.sourceDirty = before.dirty;
% A dirty diagram has no file checksum for in-memory edits. Remember both its
% meaning and its geometry so writeback cannot erase a later manual move.
[r.liveSignature,r.liveGeometry] = simunanju.layout.diagramSignature(scope);
r.liveStyle=before.appearance; r.liveNotes=noteSnapshot(scope);
r.cloneBlockOffset = offset; r.cloneMaxResidual = residual; r.cloneGeometryExact = exact;
r.linkedPID = before.semantic.linkedPID; % verified, unevaluated instance parameters
r.liveBaseline = liveBaseline; r.liveGateReason = '';
r.note = ['仅复制图形，不含原模型配置、模型工作区或数据字典，不是工程替换件。' ...
    '复制允许整体平移及最多 1 像素的坐标取整，不允许缩放块。复核图以重开的副本为基线；入选结果还须优于原画布。'];
if r.accepted
    [ok,r.liveGateReason] = simunanju.metrics.qualityGate(liveBaseline,r.metrics,r.strategy);
    if ok && r.routingOnly && residual~=0
        ok=false; r.liveGateReason='图形复制存在取整偏移；仅走线策略不移动原图的块。';
    end
    if ~ok && r.styleChanged && (strcmp(r.strategy,'style-only') || ...
            (strcmp(r.mode,'complete') && r.styleOnly && exact)) && strcmp(r.liveGateReason,'no measurable improvement')
        ok=true; r.liveGateReason='原画布质量持平；只应用显式请求的样式';
    end
    if ~ok
        trial = find(strcmp({r.trials.strategy},r.strategy),1);
        if ~isempty(trial)
            r.trials(trial).accepted = false; r.trials(trial).reason = ['原画布复核：' r.liveGateReason];
        end
        r.reason=['原画布复核：' r.liveGateReason];
        r.accepted = false; r.metrics = r.baseline; r.strategy = ''; r.file = ''; r.previewScope = '';
    end
end
if r.accepted
    r = publish(r,char(opts.OutputDir),opts.OpenPreview,scope,root,before);
else
    r.source = ''; r.scope = ''; % The temporary baseline will no longer exist.
end
r.baselineFile = r.source; r.baselineScope = r.scope;
end

function [r,offset,residual,exact] = compareCopy(scope,root,before,work,args)
[~,id] = fileparts(work); name = matlab.lang.makeValidName(['snj_baseline_' id]);
h = new_system(name,'Model','ErrorIfShadowed'); guard = onCleanup(@() close_system(h,0));
copy = name;
if strcmp(scope,root)
    copy = [name '/Diagram']; sub = add_block('built-in/SubSystem',copy);
    Simulink.BlockDiagram.copyContentsToSubsystem(root,sub);
else
    Simulink.SubSystem.copyContentsToBlockDiagram(scope,h);
end
file = fullfile(work,[name '.slx']);
save_system(h,file,'SaveDirtyReferencedModels','off','SaveModelWorkspace','off'); clear guard
h = load_system(file); guard = onCleanup(@() close_system(h,0));
[sem,geo] = signature(copy);
assert(isequaln(sem,before.semantic) && isequaln(simunanju.layout.styleSnapshot(copy),before.appearance), ...
    'simunanju:preview:CopyMismatch','图形复制后端口、连接、外观或信号元数据不一致；未发布预览。');
d = double(geo.positions)-double(before.geometry.positions);
assert(isequal(d(:,1:2),d(:,3:4)),'simunanju:preview:CopyGeometry','图形复制改变了块的尺寸；未发布预览。');
offset = [0 0]; residual = 0;
if ~isempty(d)
    delta = d(:,1:2); offset = round((min(delta,[],1)+max(delta,[],1))/2);
    residual = max(abs(delta-offset),[],'all');
end
assert(residual<=1,'simunanju:preview:CopyGeometry','扣除整体平移后，块位置仍相差 %.0f 像素（上限 1）；未发布。',residual);
exact = isequaln(geo,before.geometry);
r = simunanju.previewLayout(copy,'OutputDir',work,'OpenPreview',false,args{:});
end

function r = publish(r,out,show,scope,root,before)
% Hand off exactly two SLXs. Never overwrite or recursively clean OutputDir.
assert(~isfile(out),'simunanju:preview:Output','输出位置是文件；请选择可写的目录。');
createdParent = ~isfolder(out);
if createdParent
    [ok,msg,id] = mkdir(out); assert(ok && isfolder(out),'simunanju:preview:Output','%s',msg);
    createdParent = isempty(id); % Another caller might have created it first.
end
[ok,attr] = fileattrib(out); assert(ok,'simunanju:preview:Output','Invalid output directory.');
folder = tempname(attr.Name); viewer = []; owned = false;
try
    makePrivateDir(folder); owned = true;
    r.source = moveModel(r.source,folder); r.file = moveModel(r.file,folder);
    [~,name] = fileparts(r.file);
    assert(~bdIsLoaded(name),'simunanju:preview:Collision','Preview name is already loaded.');
    viewer = load_system(r.file);
    assert(isequaln(signature(r.previewScope),before.semantic),'simunanju:preview:CopyMismatch', ...
        '发布副本与原图的端口、连接或信号元数据不一致。');
    if show && strcmp(r.mode,'complete')
        [r.previewDisplay,viewer]=showCompletePreview(r,viewer);
    elseif show
        open_system(r.previewScope,'window'); set_param(r.previewScope,'ZoomFactor','FitSystem');
    else
        close_system(viewer,0); viewer = [];
    end
    assertUnchanged(scope,root,before);
catch err
    if ~isempty(viewer) && ishandle(viewer), close_system(viewer,0); end
    if owned, rmdir(folder,'s'); end
    if createdParent && isfolder(out), rmdir(out); end % nonrecursive: never remove a caller's files
    rethrow(err);
end
end

function file = moveModel(old,folder)
[~,name,ext] = fileparts(old); file = fullfile(folder,[name ext]);
[ok,msg] = movefile(old,file); assert(ok,'simunanju:preview:Publish','%s',msg);
end

function makePrivateDir(folder)
[ok,msg,id] = mkdir(folder); % mkdir also reports success if the directory already existed.
assert(ok && isempty(id),'simunanju:preview:Output','Cannot create private directory %s: %s',folder,msg);
end

function s = snapshot(scope,root)
s.owner = get_param(scope,'Object');
s.file = get_param(root,'FileName'); s.dirty = get_param(root,'Dirty');
s.appearance = simunanju.layout.styleSnapshot(scope);
[s.semantic,s.geometry] = signature(scope);
h = find_system(scope,'SearchDepth',1,'FindAll','on','FollowLinks','off','IncludeCommented','on','Selected','on');
s.selected = sort(h(:)); % handles, never toggled or restored by writing to the source
end

function assertUnchanged(scope,root,before)
assert(isequaln(before,snapshot(scope,root)),'simunanju:preview:SourceChanged', ...
    '预览期间源图、端口、选区或 Dirty 状态发生变化；不发布旧结果。');
end

function [sem,geo] = signature(scope)
% The existing canonical signature covers relative endpoints, labels and
% per-output logging. Also check the interface represented by In/Out blocks:
% their external port number is NOT their internal port handle's number.
[sem,geo] = simunanju.layout.diagramSignature(scope);
sem.interface = cell(0,1);
portKeys = {'Port','OutDataTypeStr','PortDimensions','SignalType','SampleTime','IsBusElementPort'};
for k = 1:numel(sem.blocks)
    b = sem.blocks{k};
    if ~ismember(b{2},{'Inport','Outport'}), continue; end
    path = [scope '/' b{1}]; keys = portKeys;
    if strcmp(get_param(path,'IsBusElementPort'),'on'), keys = [portKeys,{'PortName','Element'}]; end
    sem.interface{end+1,1} = [b(1),cellfun(@(p) get_param(path,p),keys,'UniformOutput',false)];
end
% Annotations are copied too. Compare their text independent of enumeration
% order, and track their positions when checking that the live source is intact.
notes = find_system(scope,'SearchDepth',1,'FindAll','on','FollowLinks','off','Type','annotation');
text = strings(numel(notes),1); labels = text;
for k = 1:numel(notes)
    a = get_param(notes(k),'Object'); text(k) = string(a.Text); labels(k) = string(jsonencode({a.Text,a.Position}));
end
sem.annotationText = sort(text); geo.annotations = sort(labels);
% Compare opaque instances as leaves, including any in ordinary descendants.
keys = {'ReferenceBlock','StaticLinkStatus','Mask','MaskNames','MaskValues'};
search = contentSearch(); refs = sort(find_system(scope,search{:},'Type','block','ReferenceBlock',pidReference()));
sem.linkedPID = struct('Path',{},'ReferenceBlock',{},'StaticLinkStatus',{},'Mask',{},'MaskNames',{},'MaskValues',{});
for k = 1:numel(refs)
    path = refs{k}; sem.linkedPID(k).Path = path(numel(scope)+2:end);
    for j = 1:numel(keys), sem.linkedPID(k).(keys{j}) = get_param(path,keys{j}); end
end
end

function checkScope(scope,root)
assert(strcmp(get_param(root,'BlockDiagramType'),'model') && strcmp(get_param(root,'SimulinkSubDomain'),'Simulink'), ...
    'simunanju:preview:UnsupportedModel','仅支持普通 Simulink 模型。');
assert(strcmp(get_param(root,'SimulationStatus'),'stopped'),'simunanju:preview:Running','请先停止仿真。');
while ~strcmp(scope,root)
    assert(strcmp(get_param(scope,'Type'),'block') && strcmp(get_param(scope,'BlockType'),'SubSystem') && ...
        strcmp(get_param(scope,'Mask'),'off') && strcmp(get_param(scope,'StaticLinkStatus'),'none') && ...
        strcmp(get_param(scope,'Permissions'),'ReadWrite') && strcmpi(get_param(scope,'SFBlockType'),'NONE') && ...
        isempty(get_param(scope,'ReferencedSubsystem')) && strcmp(get_param(scope,'Variant'),'off'), ...
        'simunanju:preview:ProtectedScope','不能复制受保护、引用、变体或非普通子系统：%s',scope);
    scope = get_param(scope,'Parent');
end
end

function checkContents(scope)
% Copying a subsystem also copies its descendants. Do not trigger a source
% PreCopyFcn or replay user code on save/load/close of a supposedly isolated copy.
%
% A library link, a mask or a model reference is NOT a reason to refuse the
% diagram: in this layer the instance is an ordinary block, layout only writes
% its Position, and neither the library definition nor the block's contents are
% touched. What is still refused: content that cannot be copied without running
% user code, and protected/variant/referenced subsystem content.
search = contentSearch();
b = find_system(scope,search{:},'FindAll','on','Type','block'); b(b==get_param(scope,'Handle')) = [];
callbacks = {'PreCopyFcn','CopyFcn','ClipboardFcn','LoadFcn','PreSaveFcn','PostSaveFcn','MoveFcn', ...
    'NameChangeFcn','OpenFcn','CloseFcn','ParentCloseFcn','ModelCloseFcn','DeleteFcn','DestroyFcn'};
subs=[];
if ~isempty(b)
    types = get_param(b,'BlockType'); subs = b(strcmp(types,'SubSystem'));
    ref = getParamCell(b,'ReferenceBlock');
    linked = ~cellfun(@isempty, ref);
    % A library-linked instance has no content in this model; only real
    % in-model subsystems are screened for protection/variants.
    subs = subs(~ismember(subs, b(linked)));
    assert(isempty(subs) || ...
        (all(strcmp(get_param(subs,'Permissions'),'ReadWrite')) && all(strcmp(get_param(subs,'ReferencedSubsystem'),'')) && ...
         all(strcmp(get_param(subs,'Variant'),'off'))), ...
        'simunanju:preview:ProtectedScope','含受保护、变体或引用内容的子系统；请改选不含这些块的普通图层。');
    noCallbacks(b(~linked),callbacks);
    % A callback inherited from the library definition is part of the library,
    % not code added to this model: compare with the reference instead of
    % refusing it. Only an instance-specific override is refused.
    for k = reshape(find(linked),1,[])
        compareCallbacks(b(k),ref{k},callbacks);
    end
end
notes = find_system(scope,search{:},'FindAll','on','Type','annotation');
if ~isempty(notes), noCallbacks(notes,{'LoadFcn','DeleteFcn'}); end
% Distinguish a chart from a protected scope only AFTER every other check.
% The menu can reuse an exact saved result for routing; never copy a chart
% from a dirty diagram, even when such a result exists.
if ~isempty(subs) && ~all(strcmpi(get_param(subs,'SFBlockType'),'NONE'))
    error('simunanju:preview:ChartCopy','当前图含图表或 MATLAB Function，不能复制未保存的图表。可在已保存的 SLX 副本上精修。');
end
end

function v = getParamCell(handles, key)
% get_param returns a char row for one handle; keep the cell shape stable.
v = get_param(handles, key);
if ischar(v), v = repmat({v}, numel(handles), 1); end
v = v(:);
end

function compareCallbacks(block, ref, callbacks)
refH = getSimulinkBlockHandle(char(ref));
for q = 1:numel(callbacks)
    own = get_param(block,callbacks{q});
    if refH > 0, inherited = get_param(refH,callbacks{q}); else, inherited = ''; end
    assert(isequal(own,inherited),'simunanju:preview:ExternalContext', ...
        '库链接块 %s 的 %s 与库定义不同；请改选不含该实例的图层。', ...
        getfullname(block),callbacks{q});
end
end

function args = contentSearch()
args = {'FollowLinks','off','LookUnderMasks','none','LookInsideSubsystemReference','off', ...
    'IncludeCommented','on','MatchFilter',@Simulink.match.allVariants};
end

function ref = pidReference()
ref = 'slpidlib/PID Controller';
end

function noCallbacks(handles,keys)
for k = 1:numel(keys)
    values = get_param(handles,keys{k}); if ischar(values), values = {values}; end
    assert(all(cellfun(@isempty,values)),'simunanju:preview:ExternalContext', ...
        '图形内容含 %s 回调，不能保证复制时不执行用户代码。',keys{k});
end
end
