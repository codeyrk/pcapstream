#!/usr/bin/env bash
#
# pcapstream — watch a folder of PCAP files, split large captures into
# size-bounded chunks, extract per-packet records with tshark, and index
# them into Elasticsearch under a daily rolling index.

input_folder="/var/data/"
original_file_folder="01_original"
groomed_file_folder="02_groomed"
processed_file_folder="03_processed"
completed_file_folder="05_completed"
elastic_host="http://localhost:9200"
elastic_index="pcap_details"
bulk_size=1000
chunk_file_size_in_mb=500
current_dir=`pwd`

# Override defaults from environment variables.
init_params(){

    if ! [ -z "$ELASTIC_HOST" ]
    then
        elastic_host=$ELASTIC_HOST
    fi

    if ! [ -z "$CHUNK_FILE_SIZE_MB" ]
    then
        chunk_file_size_in_mb=$CHUNK_FILE_SIZE_MB
    fi

    elastic_index=`date +%d-%m-%Y_pcap_data`

    echo "================================================================="
    echo "Params Used: "
    echo "elastic_host: $elastic_host"
    echo "elastic_index: $elastic_index"
    echo "bulk_size: $bulk_size"
    echo "chunk_file_size: $chunk_file_size_in_mb MB"
    echo "================================================================="
}

# Number of chunk buckets a capture file should be split into.
chunk_file_bucket_count(){
    file_size_mb=`du -m "$1" | cut -f1`
    if [ $file_size_mb -ge $chunk_file_size_in_mb ]
    then
        echo  `expr $file_size_mb / $chunk_file_size_in_mb`
    else
        echo 1
    fi
}

# Break a large pcap into smaller chunks under $groomed_file_folder.
break_pcap_file()
{
    pcap_file_path=`find $input_folder$original_file_folder -name "*.pcap" | head -n 1`
    if ! [ -z "$pcap_file_path" ]
    then
        echo "Breaking main pcap file: $pcap_file_path ......"
        relative_pcap_file_path=${pcap_file_path/$input_folder$original_file_folder/""}
        pcap_file_name=${relative_pcap_file_path##*/}
        relative_pcap_folder=${relative_pcap_file_path/$pcap_file_name/""}

        cd $current_dir/test-live
        groomed_folder_path=$input_folder$groomed_file_folder$relative_pcap_folder
        bucket_count=$( chunk_file_bucket_count $pcap_file_path )
        ./test-live -r $pcap_file_path -decode=false -dump=true -b $bucket_count -o $groomed_folder_path

        groom_files=(`ls $groomed_folder_path$pcap_file_name`)
        array_len=${#groom_files[@]}
        if [ $array_len -ge 1 ]
        then
            echo "Moving Pcap file: $pcap_file_path to completed folder "
            mkdir -p $input_folder$completed_file_folder$relative_pcap_folder
            mv $pcap_file_path ${pcap_file_path/$original_file_folder/$completed_file_folder}
        else
            echo "Error in breaking pcap file: $pcap_file_path"
        fi
    fi
}

# Extract per-packet tshark records from a groomed chunk into a .meta file.
process_groomed_file(){
    pcap_groomed_file_path=$1

    echo "processing sub file: $pcap_groomed_file_path ......"

    processed_folder_path=$input_folder$processed_file_folder$2
    cd $current_dir/test-live
    ./test-live -r $1 -decode=true -dump=false -o $processed_folder_path 1>/dev/null
}

# Index the tshark .meta records for this file into Elasticsearch.
load_to_db(){
    meta_file_path=(`find $input_folder$processed_file_folder$1 -name "*.meta"`)
    array_len=${#meta_file_path[@]}
    if ! [ $array_len -ge 1 ]
    then
        echo "No .meta file found for $1, skipping"
        return 1
    fi

    cd $current_dir/load-db
    output=$(./load-db -bulk $bulk_size -e $elastic_host -f $meta_file_path -x $elastic_index 2>&1)
    echo $output
    if ! [[ $output =~ "indexed :" ]];
    then
        echo "Error in saving data to elastic"
        return 1
    fi
    return 0
}


### Main loop
have_more_files_to_process=false
init_params
while :
do
    if ! $have_more_files_to_process ; then
        sleep 2
    fi
    have_more_files_to_process=false
    echo "Starting new iteration"

    # Break large pcap files into smaller chunks
    break_pcap_file

    # Process each groomed chunk and index it
    mkdir -p $input_folder$groomed_file_folder
    for pcap_groomed_file_path in `find $input_folder$groomed_file_folder -name "*pcap*.pcap"`:
    do
       if [ -z "$pcap_file_path" ]; then
           continue
       fi
       have_more_files_to_process=true
       pcap_groomed_file_path=${pcap_groomed_file_path/".pcap:"/".pcap"}

       relative_file_path=${pcap_groomed_file_path/$input_folder$groomed_file_folder/""}
       file_name=${relative_file_path##*/}
       relative_folder=${relative_file_path/$file_name/""}

       # Extract tshark records
       process_groomed_file $pcap_groomed_file_path $relative_folder

       # Index to Elasticsearch
       if ! load_to_db $relative_file_path; then
            continue
       fi

       rm $pcap_groomed_file_path
    done
done
