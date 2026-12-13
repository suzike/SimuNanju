classdef RemoveSignalForward < simunanju.actions.Action
%REMOVESIGNALFORWARD Delete the selected output's signal tree forward.
    methods
        function s=metadata(~)
            s=struct('id','removeSignalForward','labelEN','Remove Cross-Hierarchy Signal Forward', ...
                'labelZH','向前删除信号','category','signalRouting', ...
                'description','删除所选输出（或总线线段/Bus Selector 元素）向前跨层的整棵信号树；可撤销');
        end
        function tf=isEnabled(~,ctx)
            tf=strlength(ctx.SystemPath)>0&&(ctx.hasSelection()||~isempty(ctx.SelectedLines));
        end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            lines=ctx.SelectedLines; opts=struct();
            assert(numel(sel)+numel(lines)==1,'simunanju:remove:Selection','请选择一个块或一条信号线。');
            % Bus line selected: enumerate elements and let user pick.
            if isempty(sel)&&~isempty(lines)
                lh=lines(1);
                root=lineRoot(lh);
                sp=get_param(root,'SrcPortHandle');
                if isscalar(sp)&&sp>0
                    srcBlock=get_param(sp,'Parent');
                    if strcmp(get_param(srcBlock,'BlockType'),'BusCreator')
                        elements=busElements(srcBlock);
                        if isempty(elements)
                            uiwait(errordlg('无法枚举总线元素。','向前删除信号'));
                            return
                        end
                        [idx,ok]=listdlg('PromptString','删除哪个总线元素？', ...
                            'SelectionMode','single','ListString',cellstr(elements), ...
                            'ListSize',[320 180]);
                        if ~ok, return; end
                        r=simunanju.ops.removeBusElement(ctx,lh,elements(idx));
                        fprintf('向前删除总线元素：%s（%d 条线段，%d 个选择器更新）\n', ...
                            r.element,r.removedLines,r.updatedSelectors);
                        return
                    end
                end
                % Non-bus line: use its source block.
                if isscalar(sp)&&sp>0
                    assert(strcmpi(get_param(sp,'PortType'),'outport'),'simunanju:remove:Selection','请选择普通信号线。');
                    sel=get_param(get_param(sp,'Parent'),'Handle');
                    opts.Port=get_param(sp,'PortNumber');
                else
                    uiwait(errordlg('所选线段没有可识别的源。','向前删除信号'));
                    return
                end
            end
            if isfield(opts,'Port') && strcmp(get_param(sel,'BlockType'),'BusSelector')
                opts.Element=opts.Port;
            elseif numel(sel)==1&&strcmp(get_param(sel(1),'BlockType'),'BusSelector')
                signals=strtrim(split(string(get_param(sel(1),'OutputSignals')),","));
                signals=signals(strlength(signals)>0);
                if isempty(signals)
                    uiwait(errordlg('该 Bus Selector 没有输出元素。','向前删除信号'));
                    return
                end
                [idx,ok]=listdlg('PromptString','删除哪个总线元素？', ...
                    'SelectionMode','single','ListString',cellstr(signals),'ListSize',[320 160]);
                if ~ok, return; end
                opts.Element=idx;
            end
            r=simunanju.ops.removeSignalForward(ctx,sel,opts);
            if isempty(r),return;end
            if ~isempty(r.removedElements)
                fprintf('向前删除总线元素：%s（%d 条线段，%d 个目的地）\n', ...
                    r.removedElements,r.removedLines,numel(r.destinations));
            else
                fprintf('向前删除信号：%d 条线段，%d 个目的地\n', ...
                    r.removedLines,numel(r.destinations));
            end
        end
    end
end

function elements=busElements(creatorPath)
ph=get_param(creatorPath,'PortHandles');
n=numel(ph.Inport);
elements=strings(n,1);
for k=1:n
    l=get_param(ph.Inport(k),'Line');
    if l>0
        r=l; p=get_param(r,'LineParent');
        while p>0, r=p; p=get_param(r,'LineParent'); end
        elements(k)=string(get_param(r,'Name'));
    end
    if strlength(elements(k))==0, elements(k)="element"+string(k); end
end
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end
