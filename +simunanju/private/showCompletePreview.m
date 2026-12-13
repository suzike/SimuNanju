function [displayMode,viewer]=showCompletePreview(r,viewer)
% R2023b may change a clean file's line tree on first open. Do not present
% the editor's replacement drawing as the verified layout. Only the caller's
% newly loaded preview handle is owned here, never the model being arranged.
scope=r.previewScope;
try
    [sem,geo,branches]=simunanju.layout.diagramSignature(scope);
    assert(isequaln(geo,r.previewGeometry) && isequal(noteSnapshot(scope),r.previewNotes) && ...
        isequaln(simunanju.layout.styleSnapshot(scope),r.previewStyle) && ...
        isequaln(simunanju.metrics.layoutMetrics(scope),r.metrics), ...
        'simunanju:preview:OutputMismatch','已发布副本未能重现验收画布。');
    open_system(scope,'window'); set_param(scope,'ZoomFactor','FitSystem');
    [s,g,b]=simunanju.layout.diagramSignature(scope);
    if strcmp(get_param(viewer,'Dirty'),'off') && isequaln(s,sem) && isequaln(g,geo) && ...
            isequal(b,branches) && isequal(noteSnapshot(scope),r.previewNotes) && ...
            isequaln(simunanju.layout.styleSnapshot(scope),r.previewStyle)
        displayMode='editor';return
    end
    close_system(viewer,0); viewer=[];
    [~,name]=fileparts(r.file);
    assert(~bdIsLoaded(name) && strcmp(Simulink.getFileChecksum(r.file),r.previewChecksum), ...
        'simunanju:preview:OutputMismatch','预览文件发生变化。');
    h=load_system(r.file); guard=onCleanup(@()close_system(h,0));
    [s,g,b]=simunanju.layout.diagramSignature(scope);
    assert(isequaln(s,sem) && isequaln(g,geo) && isequal(b,branches) && ...
        isequal(noteSnapshot(scope),r.previewNotes) && isequaln(simunanju.layout.styleSnapshot(scope),r.previewStyle), ...
        'simunanju:preview:OutputMismatch','无法重现已验收画布。');
    folder=tempname; [ok,msg,id]=mkdir(folder); assert(ok && isempty(id),'%s',msg);
    cleanup=onCleanup(@()rmdir(folder,'s'));
    file=fullfile(folder,'canvas.png'); print(['-s' scope],'-dpng','-r110',file);
    [pixels,map]=imread(file);if ~isempty(map),pixels=ind2rgb(pixels,map);end
    clear guard cleanup
    f=figure('Name','SimuNanju · 已验收的静态画布（编辑器打开时改变了布线）', ...
        'NumberTitle','off','Color','white','Tag',['SimuNanjuCanvas_' name]);
    ax=axes('Parent',f,'Position',[0.02 0.02 0.96 0.96]); image(ax,pixels);axis(ax,'image','off');
    displayMode='image';
catch err
    if ~isempty(viewer) && ishandle(viewer),close_system(viewer,0);end
    rethrow(err);
end
end
