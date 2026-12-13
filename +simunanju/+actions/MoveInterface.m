classdef MoveInterface < simunanju.actions.Action
%MOVEINTERFACE Reorder the input or output ports of a subsystem.
    methods
        function s=metadata(~)
            s=struct('id','moveInterface','labelEN','Move Interface', ...
                'labelZH','移动接口端口','category','interface', ...
                'description','重排子系统输入/输出端口顺序，外部信号跟随端口，内部绑定不变；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            if numel(sel)~=1
                error('simunanju:interface:Selection','Select exactly one subsystem block.');
            end
            h=sel(1);
            if ~strcmp(get_param(h,'BlockType'),'SubSystem')
                error('simunanju:interface:NotSubsystem','The selected block is not a subsystem.');
            end
            if isfield(ctx.Options,'Order')
                simunanju.ops.moveInterface(ctx,h,ctx.Options);return
            end
            side=questdlg('重排哪一侧的端口？','移动接口端口','输入端口','输出端口','取消','输入端口');
            if isempty(side)||strcmp(side,'取消'), return; end
            if strcmp(side,'输入端口'), direction="in"; type='Inport';
            else, direction="out"; type='Outport'; end
            S=char(getfullname(h));
            paths=find_system(S,'SearchDepth',1,'Type','Block','BlockType',type);
            if ischar(paths), paths={paths}; end
            if numel(paths)<2
                uiwait(errordlg('该子系统少于两个此类端口。','移动接口端口'));
                return;
            end
            [~,ix]=sort(str2double(get_param(paths,'Port')));
            names=string(get_param(paths(ix),'Name'));
            order=orderDialog(names);
            if isempty(order), return; end
            r=simunanju.ops.moveInterface(ctx,h,struct('Direction',direction,'Order',order));
            fprintf('移动接口端口：%s → %s\n',strjoin(r.oldOrder,", "),strjoin(r.newOrder,", "));
        end
    end
end

function order=orderDialog(names)
order=strings(0,1);
try
    fig=uifigure('Name','移动接口端口','Position',[520 260 360 440], ...
        'WindowStyle','modal');
    lb=uilistbox(fig,'Items',cellstr(names),'Position',[20 90 320 330]);
    uibutton(fig,'Text','上移','Position',[20 50 70 28], ...
        'ButtonPushedFcn',@(~,~) moveSelection(lb,-1));
    uibutton(fig,'Text','下移','Position',[100 50 70 28], ...
        'ButtonPushedFcn',@(~,~) moveSelection(lb,1));
    uibutton(fig,'Text','取消','Position',[260 50 80 28], ...
        'ButtonPushedFcn',@(~,~) closeDialog(fig,strings(0,1)));
    uibutton(fig,'Text','应用','Position',[180 50 70 28], ...
        'ButtonPushedFcn',@(~,~) closeDialog(fig,string(lb.Items)));
    uiwait(fig);
    if isvalid(fig)
        order=fig.UserData;
        delete(fig);
    end
catch
    answer=inputdlg({'按目标顺序输入端口名（逗号分隔）：'},'移动接口端口', ...
        [2 60],{strjoin(names,',')});
    if isempty(answer), return; end
    parts=strtrim(split(string(answer{1}),","));
    order=parts(strlength(parts)>0);
end
end

function moveSelection(lb,delta)
items=lb.Items; if isempty(items), return; end
idx=find(strcmp(items,lb.Value),1);
if isempty(idx), return; end
j=idx+delta;
if j<1||j>numel(items), return; end
tmp=items{idx}; items{idx}=items{j}; items{j}=tmp;
lb.Items=items; lb.Value=items{j};
end

function closeDialog(fig,order)
fig.UserData=order;
uiresume(fig);
end
