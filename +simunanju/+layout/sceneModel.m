function scene = sceneModel(scope, opts)
%SCENEMODEL Read a diagram layer into a reusable geometry snapshot.
%   scene = simunanju.layout.sceneModel(scope)
%   scene = simunanju.layout.sceneModel(scope,'IncludeBranches',false)
%
% The function is read-only. It does not move blocks, route lines, save the
% model, open an editor, or change selection state. Handles are included for
% diagnostics during the current MATLAB session. The path, geometry and text
% fields are the stable payload for reports and candidate comparisons.
%
% Snapshot fields
%   schemaVersion  Numeric schema version, currently 1.
%   scope          Full scope path and numeric handle.
%   blocks         Direct-child block records with position and caption boxes.
%   captions       Visible and hidden block-caption estimates.
%   annotations    Direct-layer annotation text and rectangles.
%   lines          Line-tree records, one record per physical line handle.
%   segments       Nx5 [x1 y1 x2 y2 tree] physical segments.
%   labels         protectSignalLabels clearance-proxy report.
%   obstacleIndex  Rectangle obstacle table for blocks, captions and notes.
%
% The caption and label geometry is an estimate of rendered Simulink text. It
% is suitable for candidate scoring and diagnostics. Actual editor rendering
% remains the acceptance check for text placement.
arguments
    scope
    opts.IncludeBranches (1,1) logical = true
    opts.IncludeLabels (1,1) logical = true
    opts.IncludeAnnotations (1,1) logical = true
end

scopeHandle = get_param(scope,'Handle');
scopePath = getfullname(scopeHandle);
root = bdroot(scopeHandle);

query = {'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','on','IncludeCommented','on','Type','block'};
blockHandles = find_system(scopeHandle,query{:});
blockHandles = blockHandles(:);
blockHandles(blockHandles == scopeHandle) = [];
positions = readPositions(blockHandles);
if isempty(blockHandles)
    captionRects = zeros(0,4); shown = false(0,1);
else
    [captionRects,shown] = captionBoxes(blockHandles,positions,root);
end
blocks = blockRecords(blockHandles,positions,captionRects,shown,scopePath);
captions = captionRecords(blocks);

if opts.IncludeAnnotations
    annotations = annotationRecords(scopeHandle,scopePath);
else
    annotations = emptyAnnotations();
end

[metrics,detail] = simunanju.metrics.layoutMetrics(scopeHandle, ...
    'IncludeBranches',opts.IncludeBranches);
lines = lineRecords(detail.lines,detail.tree,scopePath);
segments = double(detail.segments);
lineIndex = double(detail.lineIndex(:));

if opts.IncludeLabels
    try
        labels = simunanju.layout.protectSignalLabels(scopePath);
    catch ME
        labels = emptyLabelReport(scopePath,ME);
    end
else
    labels = emptyLabelReport(scopePath,[]);
end

obstacleIndex = buildObstacleIndex(blocks,captions,annotations,labels);
scene = struct();
scene.schemaVersion = 1;
scene.scope = struct('path',scopePath,'handle',double(scopeHandle),'root',root);
scene.blocks = blocks;
scene.captions = captions;
scene.annotations = annotations;
scene.lines = lines;
scene.segments = segments;
scene.lineIndex = lineIndex;
scene.labels = labels;
scene.obstacleIndex = obstacleIndex;
scene.metrics = metrics;
scene.readOnly = true;

[valid,reason] = simunanju.layout.validateSceneModel(scene);
assert(valid,'simunanju:layout:SceneModel','Invalid scene snapshot: %s',reason);
end

function positions = readPositions(handles)
positions = zeros(0,4);
if isempty(handles), return; end
v = get_param(handles,'Position');
if ~iscell(v), v = {v}; end
positions = double(vertcat(v{:}));
if size(positions,2) ~= 4
    error('simunanju:layout:SceneModel','Block positions must be N-by-4.');
end
end

function records = blockRecords(handles,positions,captionRects,shown,scope)
records = repmat(struct('handle',0,'path','','relativePath','','type','', ...
    'name','','position',zeros(1,4),'orientation','','showName',false, ...
    'captionBox',zeros(1,4),'captionShown',false,'linkStatus',''),numel(handles),1);
for k = 1:numel(handles)
    h = handles(k); p = getfullname(h);
    records(k).handle = double(h);
    records(k).path = p;
    records(k).relativePath = p(numel(scope)+2:end);
    records(k).type = char(get_param(h,'BlockType'));
    records(k).name = char(get_param(h,'Name'));
    records(k).position = positions(k,:);
    records(k).orientation = char(get_param(h,'Orientation'));
    records(k).showName = strcmp(get_param(h,'ShowName'),'on');
    records(k).captionBox = captionRects(k,:);
    records(k).captionShown = shown(k);
    try
        records(k).linkStatus = char(get_param(h,'LinkStatus'));
    catch
        records(k).linkStatus = '';
    end
end
end

function records = captionRecords(blocks)
records = repmat(struct('owner','','box',zeros(1,4),'shown',false,'text',''),numel(blocks),1);
for k = 1:numel(blocks)
    records(k).owner = blocks(k).relativePath;
    records(k).box = blocks(k).captionBox;
    records(k).shown = blocks(k).captionShown;
    records(k).text = blocks(k).name;
end
end

function records = annotationRecords(scope,scopePath)
query = {'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','off','IncludeCommented','on','Type','annotation'};
handles = find_system(scope,query{:}); handles = handles(:);
records = repmat(struct('handle',0,'path','','type','','text','','position',zeros(1,4), ...
    'fontSize',NaN,'interpreter','','fixed',true),numel(handles),1);
for k = 1:numel(handles)
    h = handles(k); records(k).handle = double(h);
    records(k).path = sprintf('%s#annotation-%d',scopePath,k);
    records(k).type = safeParam(h,'AnnotationType','');
    obj = safeParam(h,'Object',[]);
    records(k).text = char(safeObject(obj,'Text',''));
    records(k).position = numericRect(safeObject(obj,'Position',[]));
    records(k).fontSize = numericScalar(safeObject(obj,'FontSize',NaN),NaN);
    records(k).interpreter = char(safeObject(obj,'Interpreter',''));
end
end

function records = emptyAnnotations()
records = repmat(struct('handle',0,'path','','type','','text','','position',zeros(1,4), ...
    'fontSize',NaN,'interpreter','','fixed',true),0,1);
end

function records = lineRecords(handles,tree,scope)
n = numel(handles);
records = repmat(struct('handle',0,'root',0,'tree',0,'path','','points',zeros(0,2), ...
    'srcPort',0,'dstPorts',zeros(0,1),'parent',0,'children',zeros(0,1)),n,1);
for k = 1:n
    h = handles(k); records(k).handle = double(h); records(k).tree = double(tree(k));
    root = handles(find(tree==tree(k),1)); records(k).root = double(root);
    records(k).path = sprintf('%s#line-%d',scope,k);
    records(k).points = double(get_param(h,'Points'));
    records(k).srcPort = scalarHandle(get_param(h,'SrcPortHandle'));
    records(k).dstPorts = vectorHandles(get_param(h,'DstPortHandle'));
    records(k).parent = scalarHandle(get_param(h,'LineParent'));
    records(k).children = vectorHandles(get_param(h,'LineChildren'));
end
end

function index = buildObstacleIndex(blocks,captions,annotations,labels)
capacity = 2*numel(blocks)+numel(annotations);
rects = zeros(capacity,4); kinds = strings(capacity,1); owners = strings(capacity,1); fixed = false(capacity,1); count = 0;
for k = 1:numel(blocks)
    count = count+1; rects(count,:) = blocks(k).position; kinds(count) = "block";
    owners(count) = string(blocks(k).relativePath); fixed(count) = true;
    if captions(k).shown && validRect(captions(k).box)
        count = count+1; rects(count,:) = captions(k).box; kinds(count) = "caption";
        owners(count) = string(captions(k).owner); fixed(count) = true;
    end
end
for k = 1:numel(annotations)
    if validRect(annotations(k).position)
        count = count+1; rects(count,:) = annotations(k).position; kinds(count) = "annotation";
        owners(count) = string(annotations(k).path); fixed(count) = annotations(k).fixed;
    end
end
rects = rects(1:count,:); kinds = kinds(1:count); owners = owners(1:count); fixed = fixed(1:count);
index = struct('rects',rects,'kinds',kinds,'owners',owners,'fixed',fixed, ...
    'count',count,'labelProxy',labels,'margin',2);
end

function report = emptyLabelReport(scope,err)
report = struct('scope',scope,'kind','read-only-horizontal-clearance-proxy', ...
    'namedTrees',0,'labels',0,'possibleShortages',0,'rows',struct([]), ...
    'measuredRenderedBoxes',false,'changedModel',false,'error','');
if ~isempty(err), report.error = err.message; end
end

function v = safeParam(h,name,default)
try
    v = get_param(h,name);
catch
    v = default;
end
end

function v = safeObject(obj,name,default)
try
    v = obj.(name);
catch
    v = default;
end
end

function v = numericRect(value)
v = zeros(1,4);
if isnumeric(value) && numel(value)==4 && all(isfinite(value(:)))
    v = double(reshape(value,1,4));
end
end

function v = numericScalar(value,default)
v = default;
if isnumeric(value) && isscalar(value) && isfinite(value), v = double(value); end
end

function v = scalarHandle(value)
v = 0; if isnumeric(value) && isscalar(value) && isfinite(value), v = double(value); end
end

function v = vectorHandles(value)
v = zeros(0,1);
if isnumeric(value), v = double(value(:)); v = v(isfinite(v) & v>0); end
end

function tf = validRect(r)
tf = isnumeric(r) && isequal(size(r),[1 4]) && all(isfinite(r)) && r(3)>r(1) && r(4)>r(2);
end
