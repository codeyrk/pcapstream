# pcapstream

A Go toolkit for analyzing network traffic from PCAP files. It continuously
ingests capture files, reassembles TCP streams, reconstructs application-layer
exchanges (such as HTTP), extracts connection-level metadata, and indexes the
structured results into Elasticsearch for exploration.

Useful for network troubleshooting, protocol analysis, and traffic analytics.

## How it works

```
PCAP files → stream reassembly → tshark record extraction → Elasticsearch
```

The pipeline watches an input folder, splits large captures into size-bounded
chunks, extracts per-packet records with `tshark`, and writes them to a new
daily Elasticsearch index. It ships as two Go components — `test-live`
(capture processing) and `load-db` (indexing) — packaged in a single container.

## Features

- Continuous ingestion of PCAP files from a watched directory
- Bidirectional TCP stream reassembly (gopacket / tcpassembly)
- HTTP request/response reconstruction from reassembled streams
- Connection metadata extraction (endpoints, ports, protocols, timing, byte counts)
- Size-bounded chunked processing of large captures
- Elasticsearch indexing with a daily rolling index
- Containerised, single-command deployment

## Extracted fields

`tshark` extraction is configured in `test-live/conf.json`. The default field
set is deliberately limited to **connection-level network metadata** — IPs,
ports, protocols, stream IDs, sizes, TCP flags, HTTP host/method, TLS SNI, and
DNS query names. Edit that list to suit your use case.

## Tech

Go · gopacket · Elasticsearch · Docker · tshark

## Requirements

- Go 1.14+
- Docker
- (bundled in the image) tshark / Wireshark

## Quick start

```bash
# Build the image
docker build -t pcapstream .

# Process pcaps from the mounted folder into Elasticsearch
docker run -v /path/to/pcaps:/var/data \
  -e ELASTIC_HOST=http://localhost:9200 \
  -e CHUNK_FILE_SIZE_MB=400 \
  pcapstream
```

The container reads pcaps from `/var/data`, processes them, and creates a new
daily index (`DD-MM-YYYY_pcap_data`) in Elasticsearch.

## License

MIT — see [LICENSE](LICENSE).
