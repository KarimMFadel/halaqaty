package minio

import (
	"context"
	"errors"
	"testing"
)

// The list lands under its own folder of the backup bucket, which the backup
// script prunes after 35 days, and never under daily/ or weekly/.
func TestErasedListBucket_PutsUnderItsOwnFolder(t *testing.T) {
	client := &fakeObjectClient{}
	bucket := &ErasedListBucket{client: client, bucket: "halaqaty-backups"}

	if err := bucket.PutErasedList(context.Background(), "halaqaty_erased_20261223T140506Z.csv", []byte("a,b,t\n")); err != nil {
		t.Fatalf("PutErasedList: %v", err)
	}
	if len(client.puts) != 1 {
		t.Fatalf("puts = %d, want 1", len(client.puts))
	}
	put := client.puts[0]
	if put.bucket != "halaqaty-backups" || put.object != "erased-hourly/halaqaty_erased_20261223T140506Z.csv" ||
		put.body != "a,b,t\n" || put.size != 6 || put.opts.ContentType != "text/csv" {
		t.Fatalf("put = %+v", put)
	}
}

func TestErasedListBucket_ReportsAFailedWrite(t *testing.T) {
	client := &fakeObjectClient{putErr: errors.New("denied")}
	bucket := &ErasedListBucket{client: client, bucket: "halaqaty-backups"}
	if err := bucket.PutErasedList(context.Background(), "x.csv", nil); err == nil {
		t.Fatal("a failed write was reported as written")
	}
}
