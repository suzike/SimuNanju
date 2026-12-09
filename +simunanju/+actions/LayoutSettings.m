classdef LayoutSettings < simunanju.actions.Action
%LAYOUTSETTINGS Edit layout preferences, not the current diagram.
    methods
        function s = metadata(~)
            s = struct('id','layoutSettings', 'labelEN','Layout Options…', ...
                'labelZH','布局选项…', 'category','layout', ...
                'description','设置布局预览的几何与样式选项；不修改当前模型。');
        end

        function tf = isEnabled(~,~)
            tf = true; % independent of the current selection or diagram state
        end

        function run(~,ctx)
            if ctx.DryRun || ~usejava('desktop'), return; end
            tag = 'SimuNanju_LayoutSettingsDialog';
            existing = findall(groot,'Type','figure','Tag',tag);
            if ~isempty(existing)
                figure(existing(1)); % keep the unsaved draft
                return
            end
            d = simunanju.actions.LayoutSettings.createDialog( ...
                simunanju.layoutPreferences(), @(p) simunanju.layoutPreferences('set',p));
            d.Tag = tag;
            movegui(d,'center');
            d.Visible = 'on';
        end
    end

    methods (Static, Hidden)
        function d = createDialog(initial,saveFcn)
            % Construct hidden. Tests can exercise the real buttons with an
            % in-memory writer; only the menu adapter supplies a pref writer.
            initial = simunanju.layoutPreferences('validate',initial);
            d = makeDialog(initial,saveFcn);
        end
    end
end

function d = makeDialog(initial,saveFcn)
[factory,choices] = simunanju.layoutPreferences('defaults');
d = dialog('Name','SimuNanju · 布局选项','WindowStyle','normal','Visible','off', ...
    'Units','pixels','Position',[100 100 460 408],'Resize','off', ...
    'CloseRequestFcn',@(src,~) delete(src));
try
    uicontrol(d,'Style','text','String','这些设置用于后续布局预览，不修改当前模型。', ...
        'HorizontalAlignment','left','Position',[18 370 424 22]);
    flags.IncludeBlocksWithoutPorts = tick('IncludeBlocksWithoutPorts','包含无端口的块',338);
    flags.OptimizeAutoHeights = tick('OptimizeAutoHeights','自动布局时优化块高度',307);
    flags.OptimizeRefineHeights = tick('OptimizeRefineHeights','精修布局时优化块高度',276);
    shift = popup('RefineMaxShift','精修最大位移（像素）', ...
        arrayfun(@num2str,choices.RefineMaxShift,'UniformOutput',false),243);
    flags.ApplyStyle = tick('ApplyStyle','应用以下端口与信号样式',208);
    inColor = popup('InportColor','输入端口块颜色',choices.Colors,176);
    outColor = popup('OutportColor','输出端口块颜色',choices.Colors,144);
    signals = popup('ShowPropagatedSignals','显示传播的信号名',choices.ShowPropagatedSignals,112);
    flags.ApplyStyle.Callback = @(~,~) enableStyle();
    status = uicontrol(d,'Style','text','HorizontalAlignment','left', ...
        'Position',[18 53 424 43]);
    button('Defaults','恢复工厂值',[18 14 118 30],@(~,~) showDraft(factory));
    button('Cancel','取消',[263 14 82 30],@(~,~) delete(d));
    button('Save','保存',[358 14 82 30],@saveDraft);
    showDraft(initial);
catch err
    delete(d);
    rethrow(err);
end

    function h = tick(tag,label,y)
        h = uicontrol(d,'Style','checkbox','Tag',tag,'String',label, ...
            'Position',[18 y 424 25]);
    end

    function h = popup(tag,label,items,y)
        uicontrol(d,'Style','text','String',label,'HorizontalAlignment','left', ...
            'Position',[26 y 206 22]);
        h = uicontrol(d,'Style','popupmenu','Tag',tag,'String',items, ...
            'Position',[237 y 203 26]);
    end

    function button(tag,label,pos,callback)
        uicontrol(d,'Style','pushbutton','String',label,'Tag',tag, ...
            'Position',pos,'Callback',callback);
    end

    function enableStyle()
        state = 'off';
        if flags.ApplyStyle.Value, state = 'on'; end
        set([inColor outColor signals],'Enable',state);
    end

    function showDraft(p)
        names = fieldnames(flags);
        for k = 1:numel(names), flags.(names{k}).Value = p.(names{k}); end
        shift.Value = find(choices.RefineMaxShift == p.RefineMaxShift,1);
        inColor.Value = find(strcmp(choices.Colors,p.Style.InportColor),1);
        outColor.Value = find(strcmp(choices.Colors,p.Style.OutportColor),1);
        signals.Value = find(strcmp(choices.ShowPropagatedSignals,p.Style.ShowPropagatedSignals),1);
        enableStyle();
        status.String = '点击“保存”才会写入设置；取消或关闭窗口将放弃更改。';
        status.TooltipString = '';
    end

    function saveDraft(~,~)
        p = factory;
        names = fieldnames(flags);
        for k = 1:numel(names), p.(names{k}) = logical(flags.(names{k}).Value); end
        p.RefineMaxShift = choices.RefineMaxShift(shift.Value);
        p.Style.InportColor = choices.Colors{inColor.Value};
        p.Style.OutportColor = choices.Colors{outColor.Value};
        p.Style.ShowPropagatedSignals = choices.ShowPropagatedSignals{signals.Value};
        try
            saveFcn(simunanju.layoutPreferences('validate',p));
        catch err
            status.String = ['未保存：' err.message];
            status.TooltipString = err.message;
            return % retain the draft on validation or storage failure
        end
        delete(d);
    end
end
