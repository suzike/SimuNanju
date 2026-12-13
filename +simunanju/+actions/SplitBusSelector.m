classdef SplitBusSelector < simunanju.actions.Action
%SPLITBUSSELSELECTOR Split a Bus Selector into two below a chosen output.
    methods
        function s=metadata(~)
            s=struct('id','splitBusSelector', ...
                'labelEN','Split Bus Selector Below Selected Signal', ...
                'labelZH','在所选信号下方拆分总线选择器','category','bus', ...
                'description','把 Bus Selector 拆成上下两个，选择拆分点后下方输出与目的地移到新选择器；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            if numel(sel)~=1||~strcmp(get_param(sel(1),'BlockType'),'BusSelector')
                error('simunanju:bus:NotSelector','Select exactly one Bus Selector block.');
            end
            signals=strtrim(split(string(get_param(sel(1),'OutputSignals')),","));
            signals=signals(strlength(signals)>0);
            if numel(signals)<2
                uiwait(errordlg('该 Bus Selector 少于两个输出信号。','拆分 Bus Selector'));
                return;
            end
            if isfield(ctx.Options,'AfterSignal')
                idx=ctx.Options.AfterSignal;
            else
                [idx,ok]=listdlg('PromptString','在哪个输出信号下方拆分？', ...
                    'SelectionMode','single','ListString',cellstr(signals(1:end-1)),'ListSize',[300 160]);
                if ~ok, return; end
            end
            r=simunanju.ops.splitBusSelector(ctx,sel(1),struct('AfterSignal',idx));
            fprintf('拆分 Bus Selector：%s + %s\n',r.original,r.created);
        end
    end
end
