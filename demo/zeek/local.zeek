# Demo site policy for Zeek. Mounted over the image's site/local.zeek and
# loaded by the trailing "local" in: zeek -i <SPAN_IFACE> -C local
#
# SPAN interface: point zeek at a NIC that receives a copy of the traffic
# (switch port mirror or tap), not at the host's management NIC. -C ignores
# checksums, which are often wrong on mirrored frames because of offload.

@load misc/loaded-scripts
@load misc/capture-loss
@load misc/stats
@load protocols/conn/known-hosts
@load protocols/conn/known-services
@load protocols/ssl/validate-certs

# Hourly rotation into dated directories. REQUIRED for RITA: it remembers each
# imported file by path and never reads that path again, so one ever-growing
# conn.log is imported once and then ignored. Result, relative to the logs dir:
#   archive/2026-01-31/conn.14:00:00-15:00:00.log
redef Log::default_rotation_interval = 1 hr;

function demo_rotation_path(info: Log::RotationFmtInfo): Log::RotationPath
	{
	return Log::RotationPath(
	    $dir = strftime("archive/%Y-%m-%d", info$open),
	    $file_basename = fmt("%s.%s-%s", info$path,
	                         strftime("%H:%M:%S", info$open),
	                         strftime("%H:%M:%S", info$close)));
	}

redef Log::rotation_format_func = demo_rotation_path;
