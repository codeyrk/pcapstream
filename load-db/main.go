package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"log"
	"os"
	"path/filepath"
	"strings"

	"github.com/google/gopacket/examples/util"
	"github.com/olivere/elastic"
)

const ES_BULK_COUNT = 1000

var esClient *elastic.Client
var bulkRequest *elastic.BulkService
var bulkRequestCount int

var packetDetails = flag.String("f", "", "File of tshark EK records to index (produced by test-live)")
var elasticURL = flag.String("e", "", "Elasticsearch URL")
var index = flag.String("x", "", "Elasticsearch index name")

func initElastic() {
	if *elasticURL == "" {
		log.Println("Elastic URL not specified")
		return
	}
	var err error
	esClient, err = elastic.NewClient(elastic.SetURL(*elasticURL))
	if err != nil {
		log.Println("Failed to init Elastic")
		return
	}
	bulkRequest = esClient.Bulk()
	bulkRequestCount = 0
}

func flushBulkRequests() {
	if esClient == nil {
		return
	}

	numberOfActions := bulkRequest.NumberOfActions()

	bulkResponse, err := bulkRequest.Do(context.Background())
	if err != nil {
		log.Println("bulk request failed:", err)
		return
	}

	indexed := bulkResponse.Indexed()
	if len(indexed) != numberOfActions {
		log.Println("problem with bulk request")
	} else {
		log.Println("indexed : ", bulkRequestCount)
	}
}

func pushToElastic(id string, obj interface{}) {
	if esClient == nil {
		return
	}

	testIndexName := filepath.Base(*index + ".pcap_tshark")
	testIndexName = strings.ToLower(testIndexName)
	testDocType := "bdr"

	indexRequest := elastic.NewBulkIndexRequest().
		Index(testIndexName).
		Type(testDocType).
		Id(id).
		Doc(obj)

	bulkRequest = bulkRequest.Add(indexRequest)
	bulkRequestCount += 1

	if bulkRequestCount%ES_BULK_COUNT == 0 {
		flushBulkRequests()
	}
}

func main() {
	util.Run()

	if *packetDetails == "" {
		log.Println("Packet details file not specified")
		return
	}

	initElastic()

	FILE, err := os.OpenFile(*packetDetails, os.O_RDONLY, 0666)
	if err != nil {
		log.Println("could not open packet details file:", err)
		return
	}
	defer FILE.Close()

	reader := bufio.NewReader(FILE)
	dec := json.NewDecoder(reader)

	var i int
	// tshark EK output alternates an index-metadata object and a document
	// object per record; index the document objects.
	for dec.More() {
		i++
		var obj interface{}
		if err := dec.Decode(&obj); err != nil {
			log.Fatal(err)
		}

		if i%2 == 1 {
			continue
		}

		m, ok := obj.(map[string]interface{})
		if !ok {
			continue
		}
		layers, ok := m["layers"].(map[string]interface{})
		if !ok {
			continue
		}
		tsv, ok := layers["frame_time_epoch"].([]interface{})
		if !ok || len(tsv) == 0 {
			continue
		}
		ts, _ := tsv[0].(string)
		ts = strings.Replace(ts, ".", "", -1)

		pushToElastic(ts, obj)
	}

	flushBulkRequests()
}
