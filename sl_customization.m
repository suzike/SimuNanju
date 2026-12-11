function sl_customization(cm)
%SL_CUSTOMIZATION  只注册 SimuNanju 的 Tools 和上下文菜单。
% R2023b: provider 无参返回 schema 工厂的 cell；工厂和动作回调均接收一个 cbInfo。
%
% The menu is grouped by task (see +simunanju/+actions/menuGroups.m) instead of
% listing all 37 entries flat: a flat list is hard to scan and hides the
% difference between "arrange this layer" and "edit the hierarchy".
try
    cm.addCustomMenuFcn('Simulink:ToolsMenu', @toolsMenuItems);
catch ME
    warning('SimuNanju:menu:tools', '%s', ME.message);
end
try
    cm.addCustomMenuFcn('Simulink:ContextMenu', @contextMenuItems);
catch ME
    warning('SimuNanju:menu:context', '%s', ME.message);
end
end

function items = toolsMenuItems()
items = {@(~) menuSchema('SimuNanju_ToolsMenu')};
end

function items = contextMenuItems()
items = {@(~) menuSchema('SimuNanju_ContextMenu')};
end

function schema = menuSchema(tag)
schema = sl_container_schema;
schema.label = 'SimuNanju';
schema.tag = tag;
groups = simunanju.actions.menuGroups();   % N-by-3: key, label, ids
children = cell(1, size(groups,1));
for g = 1:size(groups,1)
    row = groups(g,:);
    children{g} = groupFactory(row{1}, row{2}, row{3});
end
schema.childrenFcns = children;
end

function f = groupFactory(key, label, ids)
f = @(~) groupSchema(key, label, ids);
end

function schema = groupSchema(key, label, ids)
schema = sl_container_schema;
schema.label = label;
schema.tag = ['SimuNanjuGroup_' key];
list = simunanju.actions.registry();
keep = false(1, numel(list));
for k = 1:numel(list)
    keep(k) = any(strcmp(list(k).id(), ids));
end
actions = list(keep);
children = cell(1, numel(actions));
for k = 1:numel(actions)
    children{k} = itemFactory(actions(k));
end
schema.childrenFcns = children;
end

function f = itemFactory(action)
% Bind the scalar action; a bare closure over the loop variable would see the
% last element at callback time.
f = @(cbInfo) action.menuItem(cbInfo);
end
