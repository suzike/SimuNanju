function test_menu_stack()
%TEST_MENU_STACK  从 SimuNanju 项目路径运行；不刷新菜单，不清空现有模型或历史。
root = fileparts(fileparts(mfilename('fullpath')));
previous = cd(root);                 % 确保只会解析到本项目的 sl_customization
restoreDir = onCleanup(@() cd(previous));
key = tempname;
stackCleanup = onCleanup(@() forgetStack(key));
checkStack(key);
checkMenuAndPorts();
fprintf('SimuNanju test_menu_stack: PASS\n');
end

function checkStack(key)
ctx = simunanju.Context(key);
st = ctx.undoStack();
v = 0;
blocked = [NaN NaN];
bump();                              % 已有 undo 历史
ctx.undoable('pair', @pair);
assert(v == 3 && st.depth() == 2);
blocked = [2 1];                     % 第二个 undo 失败，第一步应补偿
expectError(@() st.undo(), 'SimuNanjuTest:blocked');
assert(v == 3 && st.peekUndoName() == "pair" && ~st.canRedo());
blocked = [NaN NaN];
st.undo();
assert(v == 1 && st.depth() == 1 && st.peekRedoName() == "pair");
ctx.undoable('empty', @() []);
expectError(@() ctx.undoable('failed empty', @fail), 'SimuNanjuTest:fail');
expectError(@() ctx.undoable('failed edit', @bumpThenFail), 'SimuNanjuTest:fail');
assert(v == 1 && st.peekUndoName() == "step" && st.peekRedoName() == "pair");
blocked = [2 3];                     % 第二个 redo 失败，历史仍可重试
expectError(@() st.redo(), 'SimuNanjuTest:blocked');
assert(v == 1 && st.depth() == 1 && st.peekRedoName() == "pair");
blocked = [NaN NaN];
st.redo();
assert(v == 3 && ~st.canRedo());
ctx.undoable('outer', @outer);
assert(v == 5 && st.depth() == 3);
st.undo();
assert(v == 3 && st.peekRedoName() == "outer");
blocked = [4 3];                     % abort 本身失败也不能遗失待回滚命令
expectError(@() ctx.undoable('blocked abort', @bumpThenFail), 'SimuNanjuTest:fail');
assert(v == 4 && st.peekRedoName() == "outer");
blocked = [NaN NaN];
st.abortGroup();
assert(v == 3 && st.peekUndoName() == "pair" && st.peekRedoName() == "outer");
ctx.DryRun = true;
ctx.undoable('dry', @fail);          % 连写闭包都不应调用
expectError(@() ctx.push('dry', @fail), 'simunanju:context:dryRun');
expectError(@() ctx.undoStack(), 'simunanju:context:dryRun');
assert(v == 3 && st.depth() == 2 && st.peekRedoName() == "outer");

    function transition(from, to)   % 特意使用无输出闭包；顺序错误会直接失败
        assert(v == from);
        if isequal(blocked, [from to]), error('SimuNanjuTest:blocked', 'blocked'); end
        v = to;
    end
    function bump()
        n = v;
        transition(n, n+1);
        ctx.push('step', @() transition(n+1, n), @() transition(n, n+1));
    end
    function pair()
        bump(); bump();
    end
    function bumpThenFail()
        bump(); fail();
    end
    function outer()
        bump();
        expectError(@() ctx.undoable('inner', @bumpThenFail), 'SimuNanjuTest:fail');
        assert(v == 4);              % 只回滚内层；外层可以继续提交
        bump();
    end
end

function checkMenuAndPorts()
% 只捕获项目自己的 provider，不查询/刷新用户的 CustomizationManager。
root = fileparts(fileparts(mfilename('fullpath')));
assert(strcmpi(which('sl_customization'), fullfile(root, 'sl_customization.m')), ...
    '请从 SimuNanju 项目目录运行，以免调用其他 Add-on 的 sl_customization。');
providers = struct();
sl_customization(struct('addCustomMenuFcn', @capture));
list = simunanju.actions.registry();
prefix = ["autoLayout","arrangePortBlocks","refineLayout"];
assert(isa(list,'simunanju.actions.Action') && numel(list) >= numel(prefix));
ids = strings(1,numel(list));
for k = 1:numel(list)
    action = list(k);
    ids(k) = string(action.id());
end
assert(isequal(ids(1:numel(prefix)),prefix), 'Existing menu order or RefineLayout registration changed.');
assert(numel(unique(ids)) == numel(ids), 'Action IDs (and hence menu tags) must be unique.');
assert(ids(4)=="completeLayout",'Complete Layout must follow the fixed three entries.');
arrangeIndex = find(ids == "arrangePortBlocks");

[~, token] = fileparts(tempname);
mdl = matlab.lang.makeValidName(['sjn_' token]);
new_system(mdl, 'Model', 'ErrorIfShadowed');
modelCleanup = onCleanup(@() close_system(mdl, 0));
sys = [mdl '/Target'];
add_block('built-in/SubSystem', sys);
stackCleanup = onCleanup(@() forgetStack(sys));
h = zeros(1,4);
for k = 1:4
    if k <= 2, kind = 'Inport'; else, kind = 'Outport'; end
    h(k) = add_block(['built-in/' kind], [sys '/P' num2str(k)], ...
        'Port', num2str(1+mod(k-1,2)));
end
outside = add_block('built-in/Gain', [mdl '/Outside']);
pos = [100 200 130 220; 40 60 70 80; 400 300 430 320; 350 80 380 100];
for k = 1:4, set_param(h(k), 'Position', pos(k,:)); end
open_system(mdl);                    % 活动图是父图，里面选中一个无关块
set_param(outside, 'Selected', 'on');
assert(strcmp(gcs, mdl));
cbInfo = struct('uiObject', get_param(sys, 'Object'));
menus = {'ToolsMenu', 'ContextMenu'};
for i = 1:numel(menus)
    provider = providers.(menus{i});
    factories = provider();
    assert(iscell(factories) && isscalar(factories) && isa(factories{1}, 'function_handle'));
    container = factories{1}(cbInfo);
    groups = container.childrenFcns;
    assert(numel(groups) == 7, 'The menu must stay grouped by task.');
    items = containers.Map('KeyType','char','ValueType','any');
    seen = strings(1,0); labels = strings(1,numel(groups));
    for g = 1:numel(groups)
        group = groups{g}(cbInfo);
        assert(strlength(string(group.label)) > 0 && ~isempty(group.childrenFcns), 'Empty submenu.');
        labels(g) = string(group.label);
        kids = group.childrenFcns;
        for k = 1:numel(kids)
            assert(isa(kids{k}, 'function_handle'));
            item = kids{k}(cbInfo);
            id = erase(string(item.tag), 'SimuNanju_');
            assert(~isKey(items, char(id)), 'Action %s appears in more than one submenu.', id);
            items(char(id)) = item;
            seen(end+1) = id; %#ok<AGROW>
        end
    end
    assert(numel(seen) == numel(ids) && all(ismember(ids, seen)), ...
        'Every registered action must appear exactly once in the menu.');
    assert(isequal(labels(1), "排布与走线") && strcmp(seen(1), "autoLayout") && ...
        strcmp(seen(2), "arrangePortBlocks") && strcmp(seen(3), "refineLayout"), ...
        'The first submenu must start with the fixed first three actions.');
    for k = 1:numel(ids)
        item = items(char(ids(k)));
        expectedState='Enabled';
        if ismember(ids(k),["undoLastEdit","redoLastEdit"]),expectedState='Disabled';end
        assert(strcmp(item.tag,"SimuNanju_" + ids(k)) && strcmp(item.state,expectedState), ...
            'Wrong tag or initial action state in %s: %s',menus{i},ids(k));
        if ids(k) == "refineLayout"
            assert(strcmp(item.label,'精修布局（保留排布）'));
        elseif ids(k) == "completeLayout"
            assert(seen(4)==ids(k) && strcmp(item.label,'一键综合布局'));
        end
        callback = item.callback;
        assert(isa(callback, 'function_handle') && nargin(callback) == 1);
    end
    set_param(h(1),'Selected','on');
    enabled=freshItem(cbInfo,provider,"completeLayout");
    assert(strcmp(enabled.state,'Enabled'));
    set_param(h(1),'Selected','off');
    note=Simulink.Annotation(sys,'do not widen a note selection');
    set_param(note.Handle,'Selected','on');
    disabled=freshItem(cbInfo,provider,"completeLayout");
    assert(strcmp(disabled.state,'Disabled'));
    expectError(@()simunanju.dispatch('completeLayout',sys),'simunanju:dispatch:disabled');
    delete(note);
    line=add_line(sys,[650 300;780 300]);set_param(line,'Selected','on');
    disabled=freshItem(cbInfo,provider,"completeLayout");
    assert(strcmp(disabled.state,'Disabled'));
    expectError(@()simunanju.dispatch('completeLayout',sys),'simunanju:dispatch:disabled');
    delete_line(line);
    arrange = items('arrangePortBlocks').callback;
end
st = simunanju.undo.ActionStack.of(sys);
arrange(cbInfo);                     % 编辑回调的子系统，而不是 gcs
aligned = positions(h);
assert(st.depth() == 1 && aligned(1,1) == aligned(2,1) && aligned(3,1) == aligned(4,1));
assert(aligned(1,2) < aligned(2,2) && aligned(3,2) < aligned(4,2));
undoItem=freshItem(cbInfo,providers.ContextMenu,"undoLastEdit");
redoItem=freshItem(cbInfo,providers.ContextMenu,"redoLastEdit");
assert(strcmp(undoItem.state,'Enabled') && contains(undoItem.label,'排列端口块') && strcmp(redoItem.state,'Disabled'));
undoFn=undoItem.callback; undoFn(cbInfo);
assert(isequal(positions(h), pos));
redoItem=freshItem(cbInfo,providers.ContextMenu,"redoLastEdit");
assert(strcmp(redoItem.state,'Enabled') && contains(redoItem.label,'排列端口块'));
redoFn=redoItem.callback; redoFn(cbInfo);
assert(isequal(positions(h), aligned));
st.undo();
ctx = simunanju.Context(sys);
ctx.DryRun = true;
portAction = list(arrangeIndex);
portAction.run(ctx);
simunanju.ops.moveBlock(ctx, h(1), pos(1,:)+5);
assert(isequal(positions(h), pos) && st.depth() == 0 && st.canRedo());

% 显式 sys 应只看到本图所选端口。未选的输出端口绝不写入。
set_param(h(1), 'Selected', 'on');
set_param(h(2), 'Selected', 'on');
simunanju.dispatch('arrangePortBlocks', sys);
changed = positions(h);
assert(isequal(changed(1:2,:), aligned(1:2,:)) && isequal(changed(3:4,:), pos(3:4,:)));
assert(st.depth() == 1 && ~st.canRedo());
simunanju.dispatch('arrangePortBlocks', sys); % 幂等调用不新建空撤销项
assert(st.depth() == 1);
st.undo();
assert(isequal(positions(h), pos));

    function capture(tag, fcn)
        switch tag
            case 'Simulink:ToolsMenu', providers.ToolsMenu = fcn;
            case 'Simulink:ContextMenu', providers.ContextMenu = fcn;
            otherwise, error('SimuNanjuTest:unexpectedMenu', 'Unexpected menu: %s', tag);
        end
    end
end

function item = freshItem(cbInfo, provider, id)
% Rebuild the schema so state/label reflect the current history.
factories = provider(); container = factories{1}(cbInfo);
groups = container.childrenFcns; item = [];
for g = 1:numel(groups)
    group = groups{g}(cbInfo);
    kids = group.childrenFcns;
    for k = 1:numel(kids)
        it = kids{k}(cbInfo);
        if strcmp(it.tag, "SimuNanju_" + id), item = it; return; end
    end
end
error('Menu item %s not found.', id);
end

function p = positions(h)
p = zeros(numel(h),4);
for k = 1:numel(h), p(k,:) = get_param(h(k), 'Position'); end
end

function expectError(fcn, id)
try
    fcn();
catch ME
    if ~strcmp(ME.identifier, id), rethrow(ME); end
    return
end
error('SimuNanjuTest:missingError', 'Expected %s.', id);
end

function fail()
error('SimuNanjuTest:fail', 'Injected failure.');
end

function forgetStack(key)
reg = simunanju.undo.ActionStack.registry();
if isKey(reg, key), remove(reg, key); end
end
