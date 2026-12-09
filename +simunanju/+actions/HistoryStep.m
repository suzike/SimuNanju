classdef HistoryStep < simunanju.actions.Action
%HISTORYSTEP Undo/redo only this diagram's in-place SimuNanju edits.
% Inspecting a menu must not create history or take over Simulink's Ctrl+Z.
    properties (SetAccess=private)
        Redo (1,1) logical
    end
    methods
        function obj=HistoryStep(redo)
            obj.Redo=redo;
        end
        function s=metadata(obj)
            if obj.Redo
                id='redoLastEdit'; en='Redo SimuNanju edit'; zh='重做 SimuNanju 编辑';
            else
                id='undoLastEdit'; en='Undo SimuNanju edit'; zh='撤销 SimuNanju 编辑';
            end
            s=struct('id',id,'labelEN',en,'labelZH',zh,'category','history', ...
                'description','只作用于当前图层的原地编辑；预览副本不占用历史。');
        end
        function tf=isEnabled(obj,ctx)
            [tf,~]=obj.available(char(ctx.SystemPath));
        end
        function run(obj,ctx)
            if ctx.DryRun,return;end
            st=ctx.undoStack();
            if obj.Redo,st.redo();else,st.undo();end
        end
        function schema=menuItem(obj,cbInfo)
            schema=menuItem@simunanju.actions.Action(obj,cbInfo); schema.state='Disabled';
            if isempty(cbInfo), return; end
            ui=cbInfo.uiObject;
            if ~(isa(ui,'Simulink.BlockDiagram') || isa(ui,'Simulink.SubSystem')),return;end
            [ok,name]=obj.available(getfullname(ui.Handle));
            if ok, schema.state='Enabled'; schema.label=[char(schema.label) '：' char(name)]; end
        end
    end
    methods (Access=private)
        function [tf,name]=available(obj,scope)
            reg=simunanju.undo.ActionStack.registry(); tf=false; name="";
            if ~isKey(reg,scope),return;end
            st=reg(scope);
            if obj.Redo,tf=st.canRedo();name=st.peekRedoName();else,tf=st.canUndo();name=st.peekUndoName();end
        end
    end
end
