classdef SplitBusSelectorByDestinations < simunanju.actions.Action
%SPLITBUSSELSELECTORBYDESTINATIONS Give each destination block its own selector.
    methods
        function s=metadata(~)
            s=struct('id','splitBusSelectorByDestinations', ...
                'labelEN','Split Bus Selector by Destination Blocks', ...
                'labelZH','按目的地块拆分总线选择器','category','bus', ...
                'description','为每个目的地块建立独立的 Bus Selector，只保留该目的地使用的信号；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            if numel(sel)~=1||~strcmp(get_param(sel(1),'BlockType'),'BusSelector')
                error('simunanju:bus:NotSelector','Select exactly one Bus Selector block.');
            end
            r=simunanju.ops.splitBusSelectorByDestinations(ctx,sel(1));
            fprintf('按目的地拆分 Bus Selector：%d 个新选择器\n',numel(r.created));
        end
    end
end
