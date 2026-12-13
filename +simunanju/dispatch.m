function dispatch(id, sys)
%DISPATCH  dispatch(id) 使用当前系统；dispatch(id, sys) 只读取 sys 的选择。
%   sys 可为模型/子系统路径或句柄。
list = simunanju.actions.registry();
ids = cell(1, numel(list));
obj = [];
for k = 1:numel(list)
    action = list(k);
    ids{k} = action.id();
    if strcmp(ids{k}, id)
        obj = action;
        break
    end
end
if isempty(obj)
    error('simunanju:dispatch:unknownAction', ...
        '未知 action: %s。可用: %s', id, strjoin(ids, ', '));
end

if nargin < 2 || isempty(sys)
    sys = gcs;
end
if isempty(sys)
    error('simunanju:dispatch:noSystem', '请先选择一个模型或子系统。');
end
sys = getfullname(sys);
% 查询失败应报错，不能把它当作无选择而编辑所有块。
[selection, lines] = simunanju.Context.diagramSelection(sys);
ctx = simunanju.Context(sys, selection);
if ~isempty(lines), ctx.SelectedLines = lines; end
if ~obj.isEnabled(ctx)
    s = obj.metadata();
    error('simunanju:dispatch:disabled', ...
        '当前选择不满足「%s」的前提条件', s.labelZH);
end
obj.run(ctx);
end
