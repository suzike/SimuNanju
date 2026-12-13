classdef CompleteLayout < simunanju.actions.AutoLayout
    %COMPLETELAYOUT One writeback for Auto, joint terminal placement and Refine.
    methods
        function s=metadata(~)
            s=struct('id','completeLayout','labelEN','Complete Layout', ...
                'labelZH','一键综合布局','category','layout', ...
                'description','依次自动布局、优化端点和精修。框选时只处理选区。一次写回、一次撤销。');
        end
        function tf=isEnabled(~,ctx)
            tf=canArrange(char(ctx.SystemPath),ctx.SelectedLines);
        end
        function schema=menuItem(obj,cbInfo)
            schema=menuItem@simunanju.actions.AutoLayout(obj,cbInfo);
            schema.state='Disabled';
            try
                sys=getfullname(cbInfo.uiObject.Handle);
                [~,lines]=simunanju.Context.diagramSelection(sys);
                if canArrange(sys,lines),schema.state='Enabled';end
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

function yes=canArrange(sys,lines)
yes=false;
if isempty(sys) || ~isempty(lines),return;end
root=bdroot(sys);
if ~strcmp(get_param(root,'SimulationStatus'),'stopped') || ...
        ~strcmp(get_param(root,'BlockDiagramType'),'model') || ~strcmp(get_param(root,'Lock'),'off')
    return
end
notes=find_system(sys,'SearchDepth',1,'FindAll','on','FollowLinks','off', ...
    'LookUnderMasks','all','Type','annotation','Selected','on');
yes=isempty(notes);
end
