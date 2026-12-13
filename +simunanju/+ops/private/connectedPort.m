function p=connectedPort(ports,requested,label)
% Never interpret cancelling the dialog as a request to delete port one.
if isempty(requested)
    connected=find(arrayfun(@(h)get_param(h,'Line')>0,ports));
    if isempty(connected),error('simunanju:remove:NoSignal','没有已连接的端口。');end
    if isscalar(connected),p=connected;return;end
    [i,ok]=listdlg('Name','删除信号','PromptString',['选择' label '端口：'], ...
        'SelectionMode','single','ListString',cellstr(string(connected)));
    if ~ok,p=[];return;end
    p=connected(i);
else
    assert(isnumeric(requested) && isreal(requested) && isscalar(requested) && ...
        requested==fix(requested) && requested>=1 && requested<=numel(ports), ...
        'simunanju:remove:Port','指定的端口号无效。');
    p=double(requested);
end
end
