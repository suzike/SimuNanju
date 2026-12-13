function [xy,info]=placeVirtualFlow(g,links,names,hgap,vgap,iterations,inputs,outputs)
%PLACEVIRTUALFLOW Use confirmed signal continuity only for column and row placement.
% The saved copy can enumerate blocks in a different order. Rebind by relative
% paths; no source handle or synthetic channel may reach the line writer.
n=numel(g.blocks); scope=getfullname(g.system);
[found,id]=ismember(names,extractAfter(string(g.blocks(:)),strlength(scope)+1));
assert(numel(id)==n && all(found) && numel(unique(id))==n, ...
    'simunanju:virtual:Scope','图层变化，无法匹配逻辑连接。');
tags=reshape(id(links.tags),size(links.tags)); bus=links.bus;
bus(:,1:2)=reshape(id(bus(:,1:2)),[],2);
% Goto has no physical output and From has no physical input. Give the
% ordering graph one middle pin on each missing side, never edit g or the SLX.
nin=g.nIn; nout=g.nOut; yi=g.inOffset; yo=g.outOffset;
for k=1:size(tags,1)
    a=tags(k,1); b=tags(k,2);
    assert(g.nOut(a)==0 && g.nIn(b)==0,'simunanju:virtual:Port','标签端口类型发生变化。');
    nout(a)=1; yo{a}=g.sz(a,2)/2;
    nin(b)=1; yi{b}=g.sz(b,2)/2;
end
arcs=[g.edges; tags ones(size(tags)); bus];
[xy,info]=simunanju.layout.layeredLayout(n,g.sz,arcs,'NIn',nin,'NOut',nout, ...
    'InOffset',yi,'OutOffset',yo,'HGap',hgap,'VGap',vgap,'RootNodes',g.rootNodes, ...
    'OrderIterations',iterations,'SiftPins',true,'InputAnchors',inputs, ...
    'OutputAnchors',outputs,'PlacementOnly',true);
info=rmfield(info,'routes'); % reroute only the real, existing trees
end
