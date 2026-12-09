function hit = repeatReceipt(op,file,suffix,key,semantic,geometry,style,fileChecksum)
%REPEATRECEIPT Remember only a verified, clean result within THIS MATLAB session.
% This is an optimization for an unchanged preview, not a solver benchmark.
% A different file, layer, request, checksum, topology, geometry or style misses.
% Callers supply the measured state; this function does not load or write models.
persistent records sizes
if isempty(records), records={}; sizes=zeros(1,0); end
hit=false; file=char(file); suffix=char(suffix); checksum=char(fileChecksum);
assert(~isempty(file)&&~isempty(checksum),'simunanju:repeat:Key','File and checksum are required.');
idx=find(cellfun(@(x) strcmp(x.file,file)&&strcmp(x.suffix,suffix),records),1);
switch char(op)
    case 'check'
        if isempty(idx),return;end
        rec=records{idx};
        hit=strcmp(rec.checksum,checksum) && isequaln(rec.key,key) && isequaln(rec.semantic,semantic) && ...
            isequaln(rec.geometry,geometry) && isequaln(rec.style,style);
        if hit
            bytes=sizes(idx); records(idx)=[]; sizes(idx)=[];
            records{end+1}=rec; sizes(end+1)=bytes;
        end
    case 'record'
        if ~isempty(idx),records(idx)=[]; sizes(idx)=[];end
        rec=struct('file',file,'suffix',suffix,'checksum',checksum,'key',key,'semantic',semantic,'geometry',geometry,'style',style);
        w=whos('rec'); capacity=32*1024*1024; if w.bytes>capacity,return;end
        records{end+1}=rec; sizes(end+1)=w.bytes;
        while numel(records)>24 || sum(sizes)>capacity,records(1)=[];sizes(1)=[];end
    otherwise
        error('simunanju:repeat:Operation','Expected check or record.');
end
end
