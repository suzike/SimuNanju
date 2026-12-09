function sl_customization(cm)
%SL_CUSTOMIZATION  只注册 SimuNanju 的 Tools 和上下文菜单。
% R2023b: provider 无参返回 schema 工厂的 cell；工厂和动作回调均接收一个 cbInfo。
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
list = simunanju.actions.registry();
children = cell(1, numel(list));
for k = 1:numel(list)
    action = list(k);  % 在具体的标量子类上创建菜单项。
    children{k} = @(cbInfo) action.menuItem(cbInfo);
end
schema.childrenFcns = children;
end
