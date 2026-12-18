classdef CompleteLayout < simunanju.actions.AutoLayout
    %COMPLETELAYOUT One writeback for Auto, joint terminal placement and Refine.
    methods
        function s=metadata(~)
            s=struct('id','completeLayout','labelEN','Complete Layout', ...
                'labelZH','一键综合布局','category','layout', ...
                'description','依次自动布局、优化端点和精修。框选时只处理选区。一次写回、一次撤销。');
        end
        function tf=isEnabled(~,ctx)
            tf=canArrange(char(ctx.SystemPath),ctx.SelectedLines,ctx.selectedHandles());
        end
        function schema=menuItem(obj,cbInfo)
            schema=menuItem@simunanju.actions.AutoLayout(obj,cbInfo);
            schema.state='Disabled';
            try
                sys=getfullname(cbInfo.uiObject.Handle);
                [blocks,lines]=simunanju.Context.diagramSelection(sys);
                if canArrange(sys,lines,cell2mat(blocks)),schema.state='Enabled';end
            catch
                % No diagram, or selection unreadable: never infer a blank canvas.
            end
        end
        function run(obj,ctx)
            assert(obj.isEnabled(ctx),'simunanju:dispatch:disabled', ...
                '请停止仿真，清除信号线和注释选择，再选择要布局的块或整层画布。');
            run@simunanju.actions.AutoLayout(obj,ctx);
        end
    end
end

function yes=canArrange(sys,lines,blocks)
yes=false;
if isempty(sys) || (isempty(blocks) && ~isempty(lines)),return;end
% A box selection in the editor also selects its internal wires. They do
% not enlarge the selection. Reject unrelated or half-connected lines.
for line=reshape(lines,1,[])
    if ~ishandle(line) || ~strcmp(get_param(line,'Parent'),sys),return;end
    rootLine=line;
    while get_param(rootLine,'LineParent')>0,rootLine=get_param(rootLine,'LineParent');end
    src=get_param(rootLine,'SrcBlockHandle'); dst=get_param(line,'DstBlockHandle');
    if ~isscalar(src) || src<=0 || isempty(dst) || any(dst<=0) || ...
            ~ismember(src,blocks) || ~all(ismember(dst,blocks)),return;end
end
root=bdroot(sys);
if ~strcmp(get_param(root,'SimulationStatus'),'stopped') || ...
        ~strcmp(get_param(root,'BlockDiagramType'),'model') || ~strcmp(get_param(root,'Lock'),'off')
    return
end
notes=find_system(sys,'SearchDepth',1,'FindAll','on','FollowLinks','off', ...
    'LookUnderMasks','all','Type','annotation','Selected','on');
yes=isempty(notes);
end
