# ---- Build stage ----
FROM golang:alpine as builder

LABEL maintainer="Yogesh Kulkarni <48403705+codeyrk@users.noreply.github.com>"

ARG currDir=$GOPATH/src/github.com/codeyrk/pcapstream

WORKDIR ${currDir}

COPY test-live test-live
COPY load-db load-db

RUN apk update && apk add --no-cache git build-base libpcap-dev

WORKDIR ${currDir}/test-live
RUN go mod tidy
RUN go mod verify
RUN GOOS=linux GOARCH=amd64 go build -ldflags "-linkmode external -extldflags -static" -o /go/bin/test-live

WORKDIR ${currDir}/load-db
RUN go mod tidy
RUN go mod verify
RUN GOOS=linux GOARCH=amd64 go build -ldflags "-linkmode external -extldflags -static" -o /go/bin/load-db

# ---- Runtime stage ----
FROM alpine:latest

RUN apk --no-cache add ca-certificates bash tshark

WORKDIR /var/src/

COPY --from=builder /go/bin/test-live test-live/
COPY test-live/conf.json test-live/
RUN chmod +x test-live/test-live
COPY --from=builder /go/bin/load-db load-db/
RUN chmod +x load-db/load-db
COPY start.sh .
RUN chmod +x start.sh

VOLUME /var/data/

CMD ./start.sh
