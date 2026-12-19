function [ok,reason] = validateSceneModel(scene)
%VALIDATESCENEMODEL Pure contract check for sceneModel snapshots.
% This function does not call Simulink and can be used by unit tests or report
% generators before consuming a snapshot from another process.
ok = false; reason = '';
if ~isstruct(scene) || ~isscalar(scene)
    reason = 'scene must be a scalar struct'; return
end
required = {'schemaVersion','scope','blocks','captions','annotations','lines', ...
    'segments','lineIndex','labels','obstacleIndex','readOnly'};
if any(~isfield(scene,required))
    reason = 'scene is missing one or more required fields'; return
end
if ~isnumeric(scene.schemaVersion) || ~isscalar(scene.schemaVersion) || scene.schemaVersion ~= 1
    reason = 'unsupported schemaVersion'; return
end
if ~isstruct(scene.scope) || ~all(isfield(scene.scope,{'path','handle','root'}))
    reason = 'scope must contain path, handle and root'; return
end
if ~islogical(scene.readOnly) || ~isscalar(scene.readOnly) || ~scene.readOnly
    reason = 'readOnly must be true'; return
end
if ~isnumeric(scene.segments) || size(scene.segments,2) ~= 5
    reason = 'segments must be an N-by-5 numeric matrix'; return
end
if ~isnumeric(scene.lineIndex) || ~isvector(scene.lineIndex) || ...
        numel(scene.lineIndex) ~= size(scene.segments,1)
    reason = 'lineIndex must match the segment count'; return
end
if ~checkRecords(scene.blocks,{'position','captionBox','relativePath'})
    reason = 'invalid block records'; return
end
if ~checkRecords(scene.captions,{'box','owner'})
    reason = 'invalid caption records'; return
end
if ~checkRecords(scene.annotations,{'position','path'})
    reason = 'invalid annotation records'; return
end
idx = scene.obstacleIndex;
if ~isstruct(idx) || ~all(isfield(idx,{'rects','kinds','owners','fixed','count'}))
    reason = 'invalid obstacleIndex fields'; return
end
if ~isnumeric(idx.rects) || size(idx.rects,2) ~= 4 || ...
        numel(idx.kinds) ~= size(idx.rects,1) || numel(idx.owners) ~= size(idx.rects,1) || ...
        numel(idx.fixed) ~= size(idx.rects,1) || idx.count ~= size(idx.rects,1)
    reason = 'obstacleIndex arrays do not agree'; return
end
ok = true;
end

function ok = checkRecords(records,fields)
ok = isstruct(records);
for k = 1:numel(fields), ok = ok && all(isfield(records,fields{k})); end
if ~ok, return; end
if isempty(records), return; end
for k = 1:numel(records)
    names = fields;
    for j = 1:numel(names)
        v = records(k).(names{j});
        if ismember(names{j},{'position','captionBox','box'})
            ok = ok && isnumeric(v) && isequal(size(v),[1 4]) && all(isfinite(v)) && v(3)>=v(1) && v(4)>=v(2);
        else
            ok = ok && (ischar(v) || isstring(v));
        end
    end
    if ~ok, return; end
end
end
