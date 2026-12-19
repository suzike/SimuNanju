function test_scene_model_contract()
%TEST_SCENE_MODEL_CONTRACT Exercise the pure scene snapshot validator.
% The test does not load Simulink and therefore catches malformed reports in a
% fast, deterministic MATLAB-only path.
base = struct('schemaVersion',1, ...
    'scope',struct('path','m','handle',1,'root','m'), ...
    'blocks',struct('position',[0 0 10 10],'captionBox',[0 0 0 0],'relativePath','A'), ...
    'captions',struct('box',[0 0 0 0],'owner','A'), ...
    'annotations',struct('position',[20 20 30 30],'path','m#annotation-1'), ...
    'lines',struct([]),'segments',zeros(0,5),'lineIndex',zeros(0,1), ...
    'labels',struct(),'obstacleIndex',struct('rects',[0 0 10 10], ...
    'kinds',"block",'owners',"A",'fixed',true,'count',1), ...
    'readOnly',true);
[ok,reason] = simunanju.layout.validateSceneModel(base);
assert(ok && isempty(reason),'Valid scene was rejected: %s',reason);
bad = base; bad.segments = zeros(1,4);
[ok,reason] = simunanju.layout.validateSceneModel(bad);
assert(~ok && contains(reason,'segments'),'Invalid segment shape was accepted.');
bad = base; bad.readOnly = false;
[ok,reason] = simunanju.layout.validateSceneModel(bad);
assert(~ok && contains(reason,'readOnly'),'Mutable scene was accepted.');
bad = base; bad.obstacleIndex.count = 2;
[ok,reason] = simunanju.layout.validateSceneModel(bad);
assert(~ok && contains(reason,'obstacleIndex'),'Inconsistent obstacle index was accepted.');
fprintf('test_scene_model_contract: all assertions passed\n');
empty = base; empty.blocks = empty.blocks([]); empty.captions = empty.captions([]);
empty.annotations = empty.annotations([]);
[ok,reason] = simunanju.layout.validateSceneModel(empty);
assert(ok && isempty(reason),'Empty scene contract was rejected: %s',reason);
end
