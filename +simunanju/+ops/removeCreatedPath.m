function removeCreatedPath(result)
%REMOVECREATEDPATH Delete the lines and port blocks created by connectAcrossHierarchy.
if isfield(result,'lines')
    for k=numel(result.lines):-1:1
        try
            if ishandle(result.lines(k)), delete_line(result.lines(k)); end
        catch
        end
    end
end
if isfield(result,'blocks')
    for k=numel(result.blocks):-1:1
        try
            if getSimulinkBlockHandle(char(result.blocks(k)))>0
                delete_block(char(result.blocks(k)));
            end
        catch
        end
    end
end
end
