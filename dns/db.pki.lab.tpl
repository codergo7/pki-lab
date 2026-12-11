; Zone pki.lab, rendered by scripts/edge.sh (envsubst, only VM_IP/BRIDGE_IP/SERIAL: $ORIGIN and $TTL must survive).
;   ${VM_IP}      the load balancer VM (multipass)
;   ${BRIDGE_IP}  the host on the multipass bridge: published ports of step-ca and the kind gateway
$ORIGIN pki.lab.
$TTL 30
@       IN SOA  dns.pki.lab. hostmaster.pki.lab. ( ${SERIAL} 60 30 3600 30 )
@       IN NS   dns.pki.lab.
dns     IN A    ${BRIDGE_IP}

; edge: what clients use, all on the load balancer
app     IN A    ${VM_IP}
pt      IN A    ${VM_IP}
lb      IN A    ${VM_IP}
ext     IN A    ${VM_IP}

; services the load balancer talks to
ca      IN A    ${BRIDGE_IP}
gw      IN A    ${BRIDGE_IP}
