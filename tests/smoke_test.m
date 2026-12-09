function smoke_test()
%SMOKE_TEST  SimuNanju 最小闭环冒烟测试（MATLAB R2023b）
%   1) 用程序构造一个"故意排得很糟"的模型
%   2) 计算布局指标
%   3) 验证撤销栈的多级/复合行为
%   4) 清理

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

fprintf('\n===== SimuNanju smoke test =====\n');
fprintf('MATLAB: %s\n', version);

[~,tag]=fileparts(tempname); mdl=['snj_smoke_' tag(end-9:end)];
h = new_system(mdl,'Model','ErrorIfShadowed');
closeOwned = onCleanup(@() close_system(h,0));

add_block('simulink/Sources/Constant', [mdl '/C1'], 'Position', [100 100 140 130]);
add_block('simulink/Math Operations/Gain', [mdl '/G1'], 'Position', [300 400 340 440]);
add_block('simulink/Sinks/Terminator', [mdl '/T1'], 'Position', [600 120 630 150]);
add_block('simulink/Sources/In1', [mdl '/In1'], 'Position', [60 300 90 320]);
add_block('simulink/Sinks/Out1', [mdl '/Out1'], 'Position', [700 500 730 520]);

add_line(mdl, 'C1/1', 'G1/1', 'autorouting', 'off');
add_line(mdl, 'G1/1', 'T1/1', 'autorouting', 'off');
add_line(mdl, 'In1/1', 'Out1/1', 'autorouting', 'off');

% 故意制造折弯：把 In1->Out1 改成绕路线
lh = get_param([mdl '/In1'], 'LineHandles');
l  = lh.Outport(1);
set_param(l, 'Points', [90 310; 400 310; 400 510; 700 510]);

% ---------- 指标 ----------
S = simunanju.metrics.layoutMetrics(mdl);
fprintf('\n--- layout metrics ---\n');
fprintf('blocks=%d lines=%d\n', S.numBlocks, S.numSignalLines);
fprintf('crossings            = %d\n', S.numCrossings);
fprintf('bends                = %d\n', S.numBends);
fprintf('nonOrthogonal        = %d\n', S.numNonOrthogonalSegments);
fprintf('notLeftToRight       = %d\n', S.numLinesNotLeftToRight);
fprintf('blockOverlaps        = %d\n', S.numBlockOverlaps);
fprintf('linesCrossingBlocks  = %d\n', S.numLinesCrossingBlocks);
fprintf('totalLineLength      = %.1f\n', S.totalLineLength);
fprintf('unusedSpaceRatio     = %.3f\n', S.unusedSpaceRatio);
fprintf('uniqueLRBoundaries   = %d\n', S.uniqueLRBoundaries);
fprintf('portBlocks=%d badX=%d badYOrder=%d\n', ...
    S.portBlockChecks.numPortBlocks, ...
    S.portBlockChecks.numIncorrectX, ...
    S.portBlockChecks.numIncorrectYOrder);
fprintf('SCORE (lower=better)= %.3f\n', S.score);
for k = 1:numel(S.unsupported)
    fprintf('  unsupported: %s (%s)\n', S.unsupported(k).name, S.unsupported(k).reason);
end

% ---------- 撤销栈 ----------
fprintf('\n--- undo stack ---\n');
st = simunanju.undo.ActionStack.of(mdl);
st.clear();
oldPos = get_param([mdl '/G1'], 'Position');
newPos = oldPos + [50 0 50 0];
st.push('move G1', ...
    @() set_param([mdl '/G1'], 'Position', oldPos), ...
    @() set_param([mdl '/G1'], 'Position', newPos));
set_param([mdl '/G1'], 'Position', newPos);
fprintf('after move  : %s\n', mat2str(get_param([mdl '/G1'], 'Position')));
st.undo();
restored = isequal(get_param([mdl '/G1'], 'Position'), oldPos);
fprintf('after undo  : %s  restored=%d\n', ...
    mat2str(get_param([mdl '/G1'], 'Position')), restored);
st.redo();
movedAgain = isequal(get_param([mdl '/G1'], 'Position'), newPos);
fprintf('after redo  : movedAgain=%d\n', movedAgain);
st.undo();
depthBefore = st.depth();

st.beginGroup('compound');
st.push('a', @() []);
st.push('b', @() []);
st.endGroup();
fprintf('depth after compound = %d (expect %d)\n', st.depth(), depthBefore + 1);
depthOk = st.depth() == depthBefore + 1;

% ---------- 结论 ----------
ok = S.numBends >= 2 && S.numSignalLines == 3 && restored && movedAgain && depthOk;
fprintf('\nSIGNAL_OK=%d\n', ok);
fprintf('=== done ===\n');

assert(ok,'simunanju:test:Smoke','Smoke test failed.');
clear closeOwned
end
