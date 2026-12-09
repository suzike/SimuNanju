function mdl = make_demo_model()
%MAKE_DEMO_MODEL  新建演示控制回路。返回可见模型名，不覆盖或关闭已有图纸。
mdl = 'simunanju_demo';
while bdIsLoaded(mdl) || ~isempty(which([mdl '.slx'])) || ~isempty(which([mdl '.mdl']))
    [~,tag]=fileparts(tempname); mdl=['simunanju_demo_' tag(end-7:end)];
end
new_system(mdl,'Model','ErrorIfShadowed');

% ---- 顶层端口 ----
add_block('simulink/Sources/In1',     [mdl '/u_ref'], 'Position', [40 260 80 280]);
add_block('simulink/Sinks/Out1',      [mdl '/y_out'], 'Position', [900 330 940 350]);
add_block('simulink/Sinks/Scope',     [mdl '/scope'], 'Position', [900 120 940 160]);

% ---- 控制器（故意错位、高度不一）----
add_block('simulink/Math Operations/Sum', [mdl '/sum_err'], ...
    'Position', [200 400 230 440], 'Inputs', '+-');
add_block('simulink/Continuous/PID Controller', [mdl '/pid'], ...
    'Position', [330 150 390 210]);
add_block('simulink/Discontinuities/Saturation', [mdl '/sat'], ...
    'Position', [520 380 560 420]);

% ---- 被控对象 ----
add_block('simulink/Continuous/Transfer Fcn', [mdl '/plant'], ...
    'Position', [650 140 720 200], 'Numerator', '[1]', 'Denominator', '[1 2]');
add_block('simulink/Math Operations/Gain', [mdl '/fb'], ...
    'Position', [700 540 730 570], 'Gain', '1');

% ---- 一个子系统（用于端口块排列演示）----
% 注意：R2023b 的默认 Subsystem 自带 In1 与 Out1，只需补第 2 个 Inport
add_block('simulink/Ports & Subsystems/Subsystem', [mdl '/filter'], ...
    'Position', [780 380 860 470]);
add_block('simulink/Sources/In1',  [mdl '/filter/In2'], 'Position', [20 120 50 140], 'Port', '2');
add_block('simulink/Math Operations/Gain', [mdl '/filter/g1'], ...
    'Position', [120 100 160 140], 'Gain', '2');
add_block('simulink/Math Operations/Sum',  [mdl '/filter/s'], ...
    'Position', [260 220 290 260], 'Inputs', '++');

% ---- 连线（autorouting off = 直接连，故意产生斜线）----
add_line(mdl, 'u_ref/1',   'sum_err/1', 'autorouting', 'on');
add_line(mdl, 'sum_err/1', 'pid/1',     'autorouting', 'on');
add_line(mdl, 'pid/1',     'sat/1',     'autorouting', 'off');
add_line(mdl, 'sat/1',     'plant/1',   'autorouting', 'on');
add_line(mdl, 'plant/1',   'y_out/1',   'autorouting', 'on');
add_line(mdl, 'plant/1',   'scope/1',   'autorouting', 'on');
add_line(mdl, 'plant/1',   'fb/1',      'autorouting', 'off');
add_line(mdl, 'fb/1',      'sum_err/2', 'autorouting', 'off');
add_line(mdl, 'sat/1',     'filter/1',  'autorouting', 'on');
add_block('simulink/Sinks/Terminator', [mdl '/term'], 'Position', [900 500 930 520]);
add_line(mdl, 'filter/1',  'term/1',    'autorouting', 'off');

% 先删掉 Subsystem 默认的 In1 -> Out1 连线
lh0 = get_param([mdl '/filter/In1'], 'LineHandles');
if lh0.Outport(1) ~= -1
    delete_line(lh0.Outport(1));
end
add_line([mdl '/filter'], 'In2/1', 'g1/1',   'autorouting', 'on');
add_line([mdl '/filter'], 'g1/1',  's/1',    'autorouting', 'on');
add_line([mdl '/filter'], 'In1/1', 's/2',    'autorouting', 'on');
add_line([mdl '/filter'], 's/1',   'Out1/1', 'autorouting', 'on');

% ---- 指标 ----
S = simunanju.metrics.layoutMetrics(mdl);
fprintf('\n=== %s 布局评分 ===\n', mdl);
fprintf('blocks=%d  lines=%d\n', S.numBlocks, S.numSignalLines);
fprintf('交叉=%d  折弯=%d  非正交=%d  重叠=%d  穿块=%d\n', ...
    S.numCrossings, S.numBends, S.numNonOrthogonalSegments, ...
    S.numBlockOverlaps, S.numLinesCrossingBlocks);
fprintf('线总长=%.0f   空白率=%.3f   边界数=%d\n', ...
    S.totalLineLength, S.unusedSpaceRatio, S.uniqueLRBoundaries);
fprintf('评分（越低越好）= %.3f\n', S.score);

% ---- 并试点排列端口块 ----
ctx = simunanju.Context(mdl, {});
act = simunanju.actions.ArrangePortBlocks();
if act.isEnabled(ctx)
    act.run(ctx);
    S2 = simunanju.metrics.layoutMetrics(mdl);
    fprintf('\n--- 排列端口块后 ---\n');
    fprintf('评分 %.3f -> %.3f\n', S.score, S2.score);
end

open_system(mdl);
end
